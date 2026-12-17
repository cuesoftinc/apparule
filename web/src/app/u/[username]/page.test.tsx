// The /u/{username} route: the shared profile link renders the profile for a
// visitor (no forward to the dashboard and its sign-in), and its link preview
// carries the person's name, picture and bio.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const headersMock = vi.fn();
vi.mock("next/headers", () => ({ headers: () => headersMock() }));
const notFound = vi.fn(() => {
  throw new Error("not found");
});
const redirect = vi.fn();
vi.mock("next/navigation", () => ({
  notFound: () => notFound(),
  redirect: (to: string) => redirect(to),
}));
const repoGet = vi.fn();
const repoMissing = vi.fn();
vi.mock("@/models/repositories/profile-preview-repo", () => ({
  profilePreviewRepo: {
    get: (...args: unknown[]) => repoGet(...args),
    missing: (...args: unknown[]) => repoMissing(...args),
  },
}));
vi.mock("./SharedProfile", () => ({
  SharedProfile: ({ username }: { username: string }) => `profile ${username}`,
}));

import SharedProfilePage, { generateMetadata } from "./page";

const params = (username: string) => ({
  params: Promise.resolve({ username }),
});

beforeEach(() => {
  vi.clearAllMocks();
  headersMock.mockResolvedValue({ get: () => null });
  repoMissing.mockResolvedValue(false);
});
afterEach(() => vi.unstubAllEnvs());

describe("/u/{username} metadata", () => {
  it("previews the person a visitor may read, on apparule.com", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    repoGet.mockResolvedValue({
      username: "ibukun.o.dairo",
      displayName: "Ibukun Dairo",
      avatarUrl: "https://cdn.example/ibukun.jpg",
      bio: "Tailored agbada,   made in Lagos.",
    });
    const m = await generateMetadata(params("Ibukun.O.Dairo"));
    expect(repoGet).toHaveBeenCalledWith("ibukun.o.dairo", expect.anything());
    expect(m.title).toBe("Ibukun Dairo (@ibukun.o.dairo) on Apparule");
    expect(m.description).toBe("Tailored agbada, made in Lagos.");
    expect(m.alternates?.canonical).toBe("/u/ibukun.o.dairo");
    expect(m.openGraph).toMatchObject({
      type: "profile",
      url: "https://apparule.com/u/ibukun.o.dairo",
      images: [
        {
          url: "https://apparule.com/og/u/ibukun.o.dairo",
          alt: "Ibukun Dairo",
          width: 1200,
          height: 630,
        },
      ],
    });
    expect(m.twitter).toMatchObject({
      card: "summary_large_image",
      title: "Ibukun Dairo (@ibukun.o.dairo) on Apparule",
    });
  });

  it("names its drawn card, which falls back to the site's own, with no picture or bio", async () => {
    repoGet.mockResolvedValue({
      username: "ada",
      displayName: "ada",
      avatarUrl: null,
      bio: "",
    });
    const m = await generateMetadata(params("ada"));
    expect(m.title).toBe("@ada on Apparule");
    expect(m.description).toMatch(/3D body/);
    expect(m.openGraph).toMatchObject({
      images: [{ url: "https://apparule.com/og/u/ada" }],
    });
  });

  it("names the person by handle alone when the profile cannot be read", async () => {
    repoGet.mockResolvedValue(null);
    const m = await generateMetadata(params("hidden.one"));
    expect(m.title).toBe("@hidden.one on Apparule");
    expect(m.alternates?.canonical).toBe("/u/hidden.one");
    expect(JSON.stringify(m)).not.toContain("cdn.example");
  });

  it("reads nothing for a name no account can hold", async () => {
    expect(await generateMetadata(params("settings"))).toEqual({
      title: "Profile — Apparule",
    });
    expect(repoGet).not.toHaveBeenCalled();
  });
});

describe("/u/{username} page", () => {
  it("renders the profile in place, never a forward to the dashboard", async () => {
    const element = await SharedProfilePage(params("Kiki.Studio"));
    expect(element.props.username).toBe("kiki.studio");
    expect(redirect).not.toHaveBeenCalled();
  });

  it("is a real 404 for a name no one holds, so search drops it", async () => {
    repoMissing.mockResolvedValue(true);
    await expect(SharedProfilePage(params("no.one"))).rejects.toThrow(
      "not found",
    );
    expect(repoMissing).toHaveBeenCalledWith("no.one", expect.anything());
  });

  it("is a 404 for an app page's name", async () => {
    await expect(SharedProfilePage(params("signup"))).rejects.toThrow(
      "not found",
    );
  });
});
