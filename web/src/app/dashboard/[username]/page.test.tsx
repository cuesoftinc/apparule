// The profile page's metadata: its canonical and link cards name the public
// link /u/{username} on this deployment's host.
import { afterEach, describe, expect, it, vi } from "vitest";

vi.mock("@/components/dashboard/profile/ProfileView", () => ({
  ProfileView: ({ username }: { username: string }) => `profile ${username}`,
}));

import ProfilePage, { generateMetadata } from "./page";

const params = (username: string) => ({
  params: Promise.resolve({ username }),
});

afterEach(() => vi.unstubAllEnvs());

describe("/dashboard/{username} metadata", () => {
  it("names the shared link as canonical on the open-source host", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const m = await generateMetadata(params("Ibukun"));
    expect(m.title).toBe("@ibukun on Apparule");
    expect(m.alternates?.canonical).toBe("/u/ibukun");
    expect(m.openGraph?.url).toBe("https://apparule.cuesoft.io/u/ibukun");
    expect(m.twitter?.title).toBe("@ibukun on Apparule");
  });

  it("names apparule.com on the commercial host", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const m = await generateMetadata(params("ibukun"));
    expect(m.openGraph?.url).toBe("https://apparule.com/u/ibukun");
  });

  it("keeps the plain title for a name no account can hold", async () => {
    expect(await generateMetadata(params("%E0%A4%A"))).toEqual({
      title: "Profile — Apparule",
    });
  });

  it("renders the profile for the username", async () => {
    const element = await ProfilePage(params("ibukun"));
    expect(element.props.username).toBe("ibukun");
  });
});
