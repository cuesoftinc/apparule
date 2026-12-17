// The /p/{post_id} route: the link preview comes from the post, and the page
// itself is the permalink body.
import { beforeEach, describe, expect, it, vi } from "vitest";

const headersMock = vi.fn();
vi.mock("next/headers", () => ({ headers: () => headersMock() }));
const repoGet = vi.fn();
const repoMissing = vi.fn();
const postId = vi.fn((id: string) => id !== "nope");
vi.mock("@/models/repositories/post-preview-repo", () => ({
  postPreviewRepo: {
    get: (...args: unknown[]) => repoGet(...args),
    missing: (...args: unknown[]) => repoMissing(...args),
  },
  isPostId: (id: string) => postId(id),
}));
vi.mock("./PostPermalink", () => ({
  PostPermalink: ({ postId }: { postId: string }) => `permalink ${postId}`,
}));

import PostPermalinkPage, { generateMetadata } from "./page";

const params = (id: string, lang?: string) => ({
  params: Promise.resolve({ id }),
  searchParams: Promise.resolve(lang ? { lang } : {}),
});

beforeEach(() => {
  vi.clearAllMocks();
  headersMock.mockResolvedValue({ get: () => null });
  repoMissing.mockResolvedValue(false);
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
      images: [{ url: expect.stringMatching(/\/og\/p\/post-1$/) }],
    });
    expect(m.twitter).toMatchObject({ card: "summary_large_image" });
    expect(m.alternates).toMatchObject({
      canonical: "/p/post-1",
      languages: { en: "/p/post-1", ar: "/p/post-1?lang=ar" },
    });
  });

  it("is its own canonical in the language its address names", async () => {
    repoGet.mockResolvedValue({
      designer: { username: "zainab", display_name: "Atelier Zainab" },
    });
    const m = await generateMetadata(params("post-1", "sw"));
    expect(m.alternates?.canonical).toBe("/p/post-1?lang=sw");
  });

  it("a post that cannot be read leaves the plain title and no preview of it", async () => {
    repoGet.mockResolvedValue(null);
    const m = await generateMetadata(params("gone"));
    expect(m).toEqual({
      title: "Post — Apparule",
      robots: { index: false, follow: false },
    });
  });

  it("renders the permalink body for the id", async () => {
    const element = await PostPermalinkPage(params("post-1"));
    expect(element.props.postId).toBe("post-1");
  });
});

describe("/p/{id} page", () => {
  it("is a 404 for an address that cannot be a post", async () => {
    await expect(PostPermalinkPage(params("nope"))).rejects.toThrow();
    await expect(PostPermalinkPage(params("post-1"))).resolves.toBeTruthy();
  });

  it("is a real 404 for a post no one can read", async () => {
    repoMissing.mockResolvedValue(true);
    await expect(PostPermalinkPage(params("post-gone"))).rejects.toThrow();
  });
});
