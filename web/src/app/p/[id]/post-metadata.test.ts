import { afterEach, describe, expect, it, vi } from "vitest";
import { FALLBACK_METADATA, postMetadata } from "./post-metadata";

const post = {
  designer: { username: "zainab", display_name: "Atelier Zainab" },
  caption:
    "Strapless Ankara dress, cut to your measure and ready in three weeks.",
  media: [
    {
      url: "https://cdn.example/look.jpg?sig=abc",
      alt_text: "Strapless dress",
      width: 800,
      height: 1000,
    },
  ],
};

afterEach(() => vi.unstubAllEnvs());

describe("postMetadata (the /p/{id} link preview)", () => {
  it("draws title, description, image and card from the post", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const m = postMetadata("p1", post);
    expect(m.title).toBe("Atelier Zainab on Apparule");
    expect(m.description).toBe(post.caption);
    expect(m.openGraph).toMatchObject({
      type: "article",
      siteName: "Apparule",
      title: "Atelier Zainab on Apparule",
      description: post.caption,
      url: "https://apparule.cuesoft.io/p/p1",
      locale: "en_GB",
      images: [
        {
          url: "https://apparule.cuesoft.io/og/p/p1",
          alt: "Strapless dress",
          width: 1200,
          height: 630,
        },
      ],
    });
    expect(m.twitter).toMatchObject({
      card: "summary_large_image",
      site: "@cuesoftinc",
      title: "Atelier Zainab on Apparule",
      images: [
        { url: "https://apparule.cuesoft.io/og/p/p1", alt: "Strapless dress" },
      ],
    });
  });

  it("clips a long caption on one line and names the designer when there is no display name", () => {
    const m = postMetadata("p1", {
      designer: { username: "zainab" },
      caption: `${"word ".repeat(80)}\n\nend`,
    });
    expect(m.title).toBe("zainab on Apparule");
    const d = String(m.description);
    expect(d.length).toBeLessThanOrEqual(200);
    expect(d.endsWith("…")).toBe(true);
    expect(d).not.toMatch(/\n/);
  });

  it("a Reel and a post with no picture both name their drawn card, never a signed media address", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const reel = postMetadata(
      "r1",
      {
        designer: { username: "zainab", display_name: "Atelier Zainab" },
        caption: "Runway walk",
        playback: { poster_url: "https://cdn.example/poster.jpg?sig=x" },
      },
      undefined,
      "r",
    );
    expect(reel.openGraph).toMatchObject({
      images: [{ url: "https://apparule.cuesoft.io/og/r/r1" }],
    });
    expect(JSON.stringify(reel)).not.toContain("sig=");
    expect(reel.twitter).toMatchObject({ card: "summary_large_image" });

    const bare = postMetadata("p2", {
      designer: { username: "zainab" },
      caption: "",
    });
    expect(bare.description).toBe("A look by zainab.");
    expect(bare.twitter).toMatchObject({ card: "summary_large_image" });
    expect(bare.openGraph).toMatchObject({
      images: [{ url: "https://apparule.cuesoft.io/og/p/p2" }],
    });
  });

  it("takes the permalink's host from the edition, never a fixed one", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(postMetadata("p1", post).openGraph).toMatchObject({
      url: "https://apparule.com/p/p1",
    });
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    expect(postMetadata("p1", post).openGraph).toMatchObject({
      url: "https://atelier.example/p/p1",
    });
  });

  it("the fallback is the plain Post title", () => {
    expect(FALLBACK_METADATA).toEqual({
      title: "Post — Apparule",
      robots: { index: false, follow: false },
    });
  });
});
