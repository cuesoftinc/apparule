import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { GarmentSketch } from "@/models";
import { ApiError } from "@/lib/api";

const auth = vi.hoisted(() => ({
  account: { username: "amara", designer: { enabled: true } } as {
    username: string;
    designer: { enabled: boolean };
  } | null,
}));
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => auth }));
const showToast = vi.hoisted(() => vi.fn());
vi.mock("@/components/dashboard/toast-context", () => ({
  useToasts: () => ({ showToast }),
}));
const repo = vi.hoisted(() => ({
  sketches: vi.fn(),
  createSketch: vi.fn(),
  attachSketch: vi.fn(),
}));
vi.mock("@/models/repositories/try-on-repo", () => ({ tryOnRepo: repo }));
const upload = vi.hoisted(() => vi.fn());
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { uploadMedia: upload },
}));
vi.mock("@/controllers/use-own-looks", () => ({
  useOwnLooks: () => ({
    state: {
      status: "ready",
      looks: [
        {
          postId: "post-9",
          title: "Wrap Dress",
          priceMinor: 1,
          currency: "NGN",
          thumbUrl: null,
        },
      ],
    },
    reload: vi.fn(),
  }),
}));
const stage = vi.hoisted(() => vi.fn());
vi.mock("@/components/dashboard/try-on/TryOnBodyStage", () => ({
  TryOnBodyStage: (p: Record<string, unknown>) => {
    stage(p);
    return <div data-testid="stage-stub" />;
  },
}));
const toPng = vi.hoisted(() => vi.fn());
vi.mock("./sketch-model", async (orig) => ({
  ...(await orig<typeof import("./sketch-model")>()),
  strokesToPng: toPng,
}));
HTMLCanvasElement.prototype.getContext = vi.fn(() => ({
  fillRect: vi.fn(),
  beginPath: vi.fn(),
  moveTo: vi.fn(),
  lineTo: vi.fn(),
  stroke: vi.fn(),
  arc: vi.fn(),
  fill: vi.fn(),
})) as never;
URL.createObjectURL = vi.fn(() => "blob:x");
URL.revokeObjectURL = vi.fn();

import { SketchStudioView, WEARERS } from "./SketchStudioView";

const sketch = (over: Partial<GarmentSketch>): GarmentSketch => ({
  id: "s1",
  title: "Wrap dress",
  status: "ready",
  preview_url: "/p.png",
  glb_url: "/g.glb",
  base_colour: "#C9A14A",
  ...over,
});

beforeEach(() => {
  vi.clearAllMocks();
  auth.account = { username: "amara", designer: { enabled: true } };
  repo.sketches.mockResolvedValue({ items: [], next_cursor: null });
});

describe("SketchStudioView", () => {
  it("offers only the wearers the API accepts", () => {
    expect(WEARERS.map((w) => w.value)).toEqual(["female", "male"]);
  });

  it("sends a non-designer to become one", () => {
    auth.account = { username: "kiki", designer: { enabled: false } };
    render(<SketchStudioView />);
    expect(screen.getByTestId("studio-designers-only")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Become a Designer" }),
    ).toHaveAttribute("href", "/dashboard/designer/onboarding");
    expect(repo.sketches).not.toHaveBeenCalled();
  });

  it("Submit needs a drawing or an upload, and a title", async () => {
    render(<SketchStudioView />);
    const submit = screen.getByRole("button", { name: "Submit" });
    expect(submit).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Title"), "Wrap dress");
    expect(submit).toBeDisabled();
    await userEvent.upload(
      screen.getByTestId("sketch-file"),
      new File(["x"], "mine.png", { type: "image/png" }),
    );
    expect(screen.getByTestId("sketch-upload-preview")).toBeInTheDocument();
    expect(submit).toBeEnabled();
  });

  it("uploads the file as a sketch and creates it with the image key", async () => {
    upload.mockResolvedValue({ id: "med-7", url: "/m" });
    repo.createSketch.mockResolvedValue(sketch({ status: "queued" }));
    render(<SketchStudioView />);
    const file = new File(["x"], "mine.png", { type: "image/png" });
    await userEvent.upload(screen.getByTestId("sketch-file"), file);
    await userEvent.type(screen.getByLabelText("Title"), " Wrap dress ");
    await userEvent.click(screen.getByRole("button", { name: "Submit" }));
    await waitFor(() =>
      expect(repo.createSketch).toHaveBeenCalledWith({
        image_key: "med-7",
        title: "Wrap dress",
      }),
    );
    expect(upload).toHaveBeenCalledWith(
      file,
      expect.objectContaining({ kind: "sketch" }),
    );
    expect(toPng).not.toHaveBeenCalled();
    await waitFor(() => expect(repo.sketches).toHaveBeenCalledTimes(2));
  });

  it("shows the safety-check line while it starts and a failure with Try Again, never a spinner", async () => {
    let fail: (e: unknown) => void = () => {};
    upload.mockImplementationOnce(
      (_file: File, o: { onSafetyCheckStarting?: () => void }) =>
        new Promise((_, reject) => {
          o.onSafetyCheckStarting?.();
          fail = reject;
        }),
    );
    render(<SketchStudioView />);
    await userEvent.upload(
      screen.getByTestId("sketch-file"),
      new File(["x"], "mine.png", { type: "image/png" }),
    );
    await userEvent.type(screen.getByLabelText("Title"), "Wrap dress");
    await userEvent.click(screen.getByRole("button", { name: "Submit" }));
    expect(await screen.findByTestId("safety-starting")).toHaveTextContent(
      "Starting the safety check, up to four minutes",
    );
    fail(
      new ApiError("service_unavailable", "x", 503, {
        reason: "moderation_unavailable",
      }),
    );
    expect(await screen.findByTestId("sketch-failure")).toHaveTextContent(
      "The safety check is still starting",
    );
    expect(screen.queryByTestId("safety-starting")).toBeNull();
    expect(screen.getByRole("button", { name: "Try Again" })).toBeEnabled();
  });

  it("lists the sketches with their status and previews a ready one in the stage", async () => {
    repo.sketches.mockResolvedValue({
      items: [
        sketch({ id: "s1", status: "ready" }),
        sketch({
          id: "s2",
          title: "Cape",
          status: "processing",
          glb_url: null,
        }),
      ],
      next_cursor: null,
    });
    render(<SketchStudioView />);
    const rows = await screen.findAllByTestId("sketch-row");
    expect(
      rows.map((r) => within(r).getByTestId("sketch-status").textContent),
    ).toEqual(["Ready", "Making 3D"]);
    expect(screen.getAllByRole("button", { name: "Preview 3D" })).toHaveLength(
      1,
    );
    await userEvent.click(screen.getByRole("button", { name: "Preview 3D" }));
    expect(await screen.findByTestId("stage-stub")).toBeInTheDocument();
    expect(stage.mock.calls.at(-1)![0]).toMatchObject({ glbUrl: "/g.glb" });
  });

  it("attaches a ready sketch to a chosen post", async () => {
    repo.sketches.mockResolvedValue({ items: [sketch({})], next_cursor: null });
    repo.attachSketch.mockResolvedValue({});
    render(<SketchStudioView />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Preview 3D" }),
    );
    const attach = await screen.findByRole("button", {
      name: "Attach to a Post",
    });
    expect(attach).toBeDisabled();
    await userEvent.click(
      screen.getByRole("combobox", { name: "Post to attach to" }),
    );
    await userEvent.click(
      await screen.findByRole("option", { name: "Wrap Dress" }),
    );
    await userEvent.click(attach);
    await waitFor(() =>
      expect(repo.attachSketch).toHaveBeenCalledWith("post-9", "s1"),
    );
  });
});
