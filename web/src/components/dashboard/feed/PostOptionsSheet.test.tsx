// The ⋯ sheet on a post: a person never sees Report on their own look; anyone
// else's offers Report, and a block from its Sent state reaches the page.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post } from "@/models";
import { ToastProvider } from "../toast-context";
import {
  announceModelTags,
  useOnModelTags,
  type ModelTagChange,
} from "@/controllers/model-tag-events";
import {
  announcePostDeleted,
  deletePost,
  useOnPostDeleted,
} from "@/controllers/post-events";
import { PostOptionsSheet } from "./PostOptionsSheet";

const fileReport = vi.fn();
const block = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: (...a: unknown[]) => block(...a),
  },
}));
const setTags = vi.fn();
const listModels = vi.fn();
vi.mock("@/models/repositories/models-repo", () => ({
  modelsRepo: { list: (...a: unknown[]) => listModels(...a) },
  modelTagsRepo: { set: (...a: unknown[]) => setTags(...a) },
}));
const removePost = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { remove: (...a: unknown[]) => removePost(...a) },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "kiki.adeyemi", display_name: "Kiki Adeyemi" },
  }),
}));

function post(username: string): Post {
  return {
    id: "p1",
    designer: {
      id: "d1",
      username,
      display_name: "Amara Designs",
      avatar_url: null,
      verified: true,
    },
    caption: "A look",
    style_tags: [],
    base_price_cents: null,
    currency: "NGN",
    turnaround_days: 14,
    media: [],
    like_count: 0,
    comment_count: 0,
    liked: false,
    saved: false,
    created_at: new Date().toISOString(),
  };
}

function mountSheet(p: Post, onBlocked = vi.fn()) {
  render(
    <ToastProvider>
      <PostOptionsSheet
        post={p}
        onOpenChange={() => undefined}
        onBlocked={onBlocked}
      />
    </ToastProvider>,
  );
  return onBlocked;
}

beforeEach(() => {
  fileReport.mockReset().mockResolvedValue({ id: "r1" });
  block.mockReset().mockResolvedValue(undefined);
  setTags.mockReset();
  removePost.mockReset().mockResolvedValue(undefined);
  listModels.mockReset().mockResolvedValue({ items: [], next_cursor: null });
});

describe("PostOptionsSheet", () => {
  it("has no Report on your own post", () => {
    mountSheet(post("kiki.adeyemi"));
    expect(
      screen.getByRole("menuitem", { name: "Copy Link" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("menuitem", { name: "Report Post" })).toBeNull();
  });

  it("reports someone else's post, and Block from Sent reaches the page with the post as its source", async () => {
    const onBlocked = mountSheet(post("amara.designs"));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Report Post" }),
    );
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    await userEvent.click(
      await screen.findByRole("button", { name: "Block Amara Designs" }),
    );
    await userEvent.click(
      within(
        screen.getByRole("dialog", { name: "Block Amara Designs?" }),
      ).getByRole("button", { name: "Block Amara Designs" }),
    );
    await waitFor(() => expect(onBlocked).toHaveBeenCalledTimes(1));
    expect(block).toHaveBeenCalledWith("amara.designs", {
      kind: "post",
      id: "p1",
    });
    expect(
      await screen.findByText("You blocked @amara.designs"),
    ).toBeInTheDocument();
  });
});

describe("Not Interested", () => {
  const mountWith = (p: Post, onNotInterested?: (post: Post) => void) =>
    render(
      <ToastProvider>
        <PostOptionsSheet
          post={p}
          onOpenChange={() => undefined}
          onNotInterested={onNotInterested}
        />
      </ToastProvider>,
    );

  it("is offered on someone else's post in a list that can drop it", async () => {
    const onNotInterested = vi.fn();
    mountWith(post("amara.designs"), onNotInterested);
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Not Interested" }),
    );
    expect(onNotInterested).toHaveBeenCalledWith(
      expect.objectContaining({ id: "p1" }),
    );
  });

  it("is not offered on your own post or where the page cannot drop the post", () => {
    const { unmount } = mountWith(post("kiki.adeyemi"), vi.fn());
    expect(
      screen.queryByRole("menuitem", { name: "Not Interested" }),
    ).toBeNull();
    unmount();
    mountWith(post("amara.designs"));
    expect(
      screen.queryByRole("menuitem", { name: "Not Interested" }),
    ).toBeNull();
  });
});

describe("Send in Message", () => {
  it("opens the Send To picker for this post", async () => {
    const onSend = vi.fn();
    const p = post("amara.designs");
    render(
      <ToastProvider>
        <PostOptionsSheet
          post={p}
          onOpenChange={() => undefined}
          onSend={onSend}
        />
      </ToastProvider>,
    );
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Send in Message" }),
    );
    expect(onSend).toHaveBeenCalledWith(p);
  });

  it("is absent where the screen has no picker", () => {
    mountSheet(post("amara.designs"));
    expect(
      screen.queryByRole("menuitem", { name: "Send in Message" }),
    ).toBeNull();
  });
});

describe("Edit Tags", () => {
  const tag = (username: string, name: string) => ({
    id: `acc-${username}`,
    username,
    display_name: name,
    avatar_url: null,
  });
  const tagged = (username: string): Post => ({
    ...post(username),
    model_tags: [tag("ada.eze", "Ada Eze"), tag("funmi.b", "Funmi B")],
  });

  it("is in the menu on your own look only", () => {
    const { unmount } = render(
      <ToastProvider>
        <PostOptionsSheet
          post={post("kiki.adeyemi")}
          onOpenChange={() => undefined}
        />
      </ToastProvider>,
    );
    expect(
      screen.getByRole("menuitem", { name: "Tag Models" }),
    ).toBeInTheDocument();
    unmount();
    mountSheet(post("amara.designs"));
    expect(screen.queryByRole("menuitem", { name: "Tag Models" })).toBeNull();
  });

  it("opens prefilled with the current tags, saves the new set and announces it", async () => {
    const heard: ModelTagChange[] = [];
    function Listener() {
      useOnModelTags((change) => heard.push(change));
      return null;
    }
    setTags.mockResolvedValue({ model_tags: [tag("funmi.b", "Funmi B")] });
    render(
      <ToastProvider>
        <Listener />
        <PostOptionsSheet
          post={tagged("kiki.adeyemi")}
          onOpenChange={() => undefined}
        />
      </ToastProvider>,
    );
    await userEvent.click(screen.getByRole("menuitem", { name: "Tag Models" }));
    const dialog = await screen.findByRole("dialog", { name: "Tag Models" });
    expect(within(dialog).getByTestId("tag-count")).toHaveTextContent("2 of 5");
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Remove Ada Eze" }),
    );
    await userEvent.click(within(dialog).getByTestId("tag-done"));
    await waitFor(() =>
      expect(setTags).toHaveBeenCalledWith("p1", ["funmi.b"]),
    );
    await waitFor(() =>
      expect(heard).toEqual([
        { postId: "p1", modelTags: [tag("funmi.b", "Funmi B")] },
      ]),
    );
    expect(await screen.findByText("Tags updated")).toBeInTheDocument();
  });

  it("says so when the tags do not save and announces nothing", async () => {
    setTags.mockRejectedValue(new Error("down"));
    const spy = vi.fn();
    function Listener() {
      useOnModelTags(spy);
      return null;
    }
    render(
      <ToastProvider>
        <Listener />
        <PostOptionsSheet
          post={tagged("kiki.adeyemi")}
          onOpenChange={() => undefined}
        />
      </ToastProvider>,
    );
    await userEvent.click(screen.getByRole("menuitem", { name: "Tag Models" }));
    await userEvent.click(await screen.findByTestId("tag-done"));
    expect(
      await screen.findByText("Couldn't update the tags"),
    ).toBeInTheDocument();
    expect(spy).not.toHaveBeenCalled();
    void announceModelTags;
  });
});

describe("Delete Post", () => {
  it("is in the menu on your own look only", () => {
    const { unmount } = render(
      <ToastProvider>
        <PostOptionsSheet
          post={post("kiki.adeyemi")}
          onOpenChange={() => undefined}
        />
      </ToastProvider>,
    );
    expect(
      screen.getByRole("menuitem", { name: "Delete Post" }),
    ).toBeInTheDocument();
    unmount();
    mountSheet(post("amara.designs"));
    expect(screen.queryByRole("menuitem", { name: "Delete Post" })).toBeNull();
  });

  function mountOwn(onDeleted = vi.fn()) {
    const heard: string[] = [];
    function Listener() {
      useOnPostDeleted((id) => heard.push(id));
      return null;
    }
    render(
      <ToastProvider>
        <Listener />
        <PostOptionsSheet
          post={post("kiki.adeyemi")}
          onOpenChange={() => undefined}
          onDeleted={onDeleted}
        />
      </ToastProvider>,
    );
    return { heard, onDeleted };
  }

  it("asks first and deletes nothing on Cancel", async () => {
    const { heard, onDeleted } = mountOwn();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Delete Post" }),
    );
    const dialog = await screen.findByRole("dialog", { name: "Delete Post?" });
    expect(removePost).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Cancel" }),
    );
    expect(removePost).not.toHaveBeenCalled();
    expect(heard).toEqual([]);
    expect(onDeleted).not.toHaveBeenCalled();
  });

  it("deletes on confirm, announces it so the lists drop it, and tells the page", async () => {
    const { heard, onDeleted } = mountOwn();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Delete Post" }),
    );
    const dialog = await screen.findByRole("dialog", { name: "Delete Post?" });
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Delete Post" }),
    );
    await waitFor(() => expect(removePost).toHaveBeenCalledWith("p1"));
    await waitFor(() => expect(heard).toEqual(["p1"]));
    expect(onDeleted).toHaveBeenCalledTimes(1);
    expect(await screen.findByText("Post deleted")).toBeInTheDocument();
  });

  it("keeps the post and says so when the delete fails", async () => {
    removePost.mockRejectedValue(new Error("down"));
    const { heard, onDeleted } = mountOwn();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Delete Post" }),
    );
    const dialog = await screen.findByRole("dialog", { name: "Delete Post?" });
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Delete Post" }),
    );
    expect(
      await screen.findByText("Post not deleted. Try again."),
    ).toBeInTheDocument();
    expect(heard).toEqual([]);
    expect(onDeleted).not.toHaveBeenCalled();
    void announcePostDeleted;
  });

  it("sends one delete however many times it is confirmed", async () => {
    let finish!: () => void;
    removePost.mockReturnValue(new Promise<void>((r) => (finish = r)));
    const first = deletePost("p9", () => removePost("p9"));
    const second = deletePost("p9", () => removePost("p9"));
    finish();
    await Promise.all([first, second]);
    expect(removePost).toHaveBeenCalledTimes(1);
  });
});
