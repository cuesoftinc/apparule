import { describe, expect, it, vi } from "vitest";

const { redirect } = vi.hoisted(() => ({
  redirect: vi.fn((to: string): never => {
    throw new Error(`redirect:${to}`);
  }),
}));
vi.mock("next/navigation", () => ({ redirect }));

import DiscoverPage from "./page";

describe("/dashboard/discover", () => {
  it("opens Explore, not a profile", () => {
    expect(() => DiscoverPage()).toThrow("redirect:/dashboard/explore");
  });
});
