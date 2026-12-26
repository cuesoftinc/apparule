import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ToastProvider } from "@/components/dashboard/toast-context";
import type { ModelProfile } from "@/models/entities/modelling";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "amara.designs" },
  }),
}));
vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => "GBP",
}));
vi.mock("./BookingDialog", () => ({ BookingDialog: () => null }));
vi.mock("@/components/dashboard/post/PostDialog", () => ({
  PostDialog: ({ postId }: { postId: string | null }) =>
    postId ? <div data-testid="post-dialog-open">{postId}</div> : null,
}));

const get = vi.fn();
const taggedPosts = vi.fn();
const uploadPicture = vi.fn();
const mine = vi.fn();
const addPortfolio = vi.fn();
vi.mock("@/models/repositories/models-repo", () => ({
  modelsRepo: {
    get: (...a: unknown[]) => get(...a),
    taggedPosts: (...a: unknown[]) => taggedPosts(...a),
    uploadPicture: (...a: unknown[]) => uploadPicture(...a),
    mine: (...a: unknown[]) => mine(...a),
    addPortfolio: (...a: unknown[]) => addPortfolio(...a),
    save: vi.fn(),
    removePortfolio: vi.fn(),
  },
  modelTagsRepo: {},
}));

import { ModelEditorScreen } from "./ModelEditorScreen";
import { ModelProfileScreen } from "./ModelProfileScreen";

const item = (n: number) => ({
  id: `pf-${n}`,
  kind: n % 2 ? ("walk" as const) : ("shoot" as const),
  title: `Picture ${n}`,
  occurred_on: "2026-10-01",
  event_id: null,
  media_id: null,
  media_url: `/demo/outfit-w0${n}.jpg`,
});

const profile: ModelProfile = {
  person: {
    id: "acc-ada",
    username: "ada.eze",
    display_name: "Ada Eze",
    avatar_url: null,
  },
  headline: "Runway",
  bio: "",
  height_cm: 178,
  sizes: {},
  city: "Lagos",
  bookable: true,
  walks_count: 2,
  shoots_count: 1,
  portfolio: [item(1), item(2), item(3)],
  tagged_posts_count: 1,
  my_booking_open: true,
};

function screen_() {
  return render(
    <ToastProvider>
      <ModelProfileScreen username="ada.eze" />
    </ToastProvider>,
  );
}

beforeEach(() => {
  [get, taggedPosts, uploadPicture, mine, addPortfolio].forEach((m) =>
    m.mockReset(),
  );
  get.mockResolvedValue(profile);
  taggedPosts.mockResolvedValue({
    items: [
      {
        id: "post-1",
        caption: "Gown",
        like_count: 3,
        comment_count: 1,
        media: [{ url: "/demo/outfit-w00.jpg", alt_text: "Gown" }],
      },
    ],
    next_cursor: null,
  });
});

describe("portfolio viewer on the model profile", () => {
  it("opens a portfolio picture full screen and walks across the portfolio", async () => {
    screen_();
    await userEvent.click(
      await screen.findByRole("button", { name: "Open Picture 2" }),
    );
    const viewer = await screen.findByTestId("portfolio-viewer");
    expect(viewer).toBeInTheDocument();
    expect(screen.getByTestId("viewer-count")).toHaveTextContent("2 of 3");
    expect(screen.getByAltText("Picture 2")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Next picture" }));
    expect(screen.getByTestId("viewer-count")).toHaveTextContent("3 of 3");
    expect(screen.getByRole("button", { name: "Next picture" })).toBeDisabled();
    await userEvent.click(
      screen.getByRole("button", { name: "Previous picture" }),
    );
    await userEvent.keyboard("{ArrowLeft}");
    expect(screen.getByTestId("viewer-count")).toHaveTextContent("1 of 3");
    expect(
      screen.getByRole("button", { name: "Previous picture" }),
    ).toBeDisabled();
  });

  it("closes with the close button and with Escape", async () => {
    screen_();
    await userEvent.click(
      await screen.findByRole("button", { name: "Open Picture 1" }),
    );
    await userEvent.click(await screen.findByRole("button", { name: "Close" }));
    await waitFor(() =>
      expect(screen.queryByTestId("portfolio-viewer")).toBeNull(),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Open Picture 3" }),
    );
    await screen.findByTestId("portfolio-viewer");
    await userEvent.keyboard("{Escape}");
    await waitFor(() =>
      expect(screen.queryByTestId("portfolio-viewer")).toBeNull(),
    );
  });

  it("opens the post's detail from a Tagged Looks tile", async () => {
    screen_();
    await userEvent.click(
      await screen.findByRole("tab", { name: "Tagged Looks" }),
    );
    await userEvent.click(await screen.findByRole("button", { name: "Gown" }));
    expect(await screen.findByTestId("post-dialog-open")).toHaveTextContent(
      "post-1",
    );
  });
});

describe("portfolio upload in the editor", () => {
  it("sends the picture as an event_cover upload and saves its id", async () => {
    mine.mockResolvedValue({
      headline: "",
      bio: "",
      height_cm: null,
      sizes: {},
      city: null,
      bookable: true,
      rate_note: "",
      portfolio: [],
    });
    uploadPicture.mockResolvedValue({ id: "m1", url: "/media/m1" });
    addPortfolio.mockResolvedValue({
      ...item(1),
      id: "new",
      media_id: "m1",
      media_url: "/media/m1",
    });
    render(
      <ToastProvider>
        <ModelEditorScreen />
      </ToastProvider>,
    );
    await userEvent.click(await screen.findByTestId("portfolio-add"));
    const file = new File(["x"], "walk.jpg", { type: "image/jpeg" });
    await userEvent.upload(screen.getByTestId("media-input"), file);
    expect(uploadPicture).toHaveBeenCalledWith(
      file,
      expect.any(Function),
      expect.any(Function),
    );
    expect(await screen.findByTestId("portfolio-picture")).toHaveTextContent(
      "walk.jpg",
    );
    await userEvent.type(screen.getByLabelText("Title"), "Spring show");
    await userEvent.click(screen.getByRole("button", { name: "Add" }));
    await waitFor(() =>
      expect(addPortfolio).toHaveBeenCalledWith(
        expect.objectContaining({
          title: "Spring show",
          media_id: "m1",
        }),
      ),
    );
    // The API takes the upload's id only (PortfolioInput.media_id).
    expect(addPortfolio.mock.calls[0]![0]).not.toHaveProperty("media_url");
  });
});
