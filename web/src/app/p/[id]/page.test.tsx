// The /p/{post_id} route: the link preview comes from the post, and the page
// itself is the permalink body.
import { beforeEach, describe, expect, it, vi } from "vitest";

const headersMock = vi.fn();
vi.mock("next/headers", () => ({ headers: () => headersMock() }));
const repoGet = vi.fn();
vi.mock("@/models/repositories/post-preview-repo", () => ({
  postPreviewRepo: { get: (...args: unknown[]) => repoGet(...args) },
}));
vi.mock("./PostPermalink", () => ({
  PostPermalink: ({ postId }: { postId: string }) => `permalink ${postId}`,
}));

import PostPermalinkPage, { generateMetadata } from "./page";

const params = (id: string) => ({ params: Promise.resolve({ id }) });

beforeEach(() => {
  vi.clearAllMocks();
  headersMock.mockResolvedValue({ get: () => null });
});

describe("/p/{id} metadata", () => {
  it("sets OpenGraph and Twitter tags from the post, read for a visitor", async () => {
    repoGet.mockResolvedValue({
      designer: { username: "zainab", display_name: "Atelier Zainab" },
      caption: "Strapless Ankara dress",
      media: [{ url: "https://cdn.example/look.jpg", alt_text: "Dress" }],
    });
    const m = await generateMetadata(params("post-1"));
    expect(repoGet).toHaveBeenCalledWith("post-1", expect.anything());
    expect(m.title).toBe("Atelier Zainab on Apparule");
    expect(m.openGraph?.title).toBe("Atelier Zainab on Apparule");
    expect(m.openGraph?.description).toBe("Strapless Ankara dress");
    expect(m.openGraph).toMatchObject({
      images: [{ url: "https://cdn.example/look.jpg" }],
    });
    expect(m.twitter).toMatchObject({ card: "summary_large_image" });
  });

  it("a post that cannot be read leaves the plain title and no preview of it", async () => {
    repoGet.mockResolvedValue(null);
    const m = await generateMetadata(params("gone"));
    expect(m).toEqual({ title: "Post — Apparule" });
  });

  it("renders the permalink body for the id", async () => {
    const element = await PostPermalinkPage(params("post-1"));
    expect(element.props.postId).toBe("post-1");
  });
});
