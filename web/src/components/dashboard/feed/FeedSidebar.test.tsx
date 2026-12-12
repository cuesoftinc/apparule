// B1 right column: each suggested designer shows their photo, the default silhouette when there is none.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";

vi.mock("@/controllers/use-vault", () => ({
  useVault: () => ({ sessions: [], freshness: null }),
}));
vi.mock("@/controllers/use-suggestions", () => ({
  useSuggestions: () => ({
    loading: false,
    toggleFollow: vi.fn(),
    rows: [
      {
        username: "tunde.o",
        display_name: "Tunde Okafor",
        avatar_url: "https://img.example/tunde.jpg",
        verified: true,
        is_designer: true,
        meta: "Agbada",
        viewer_follows: false,
      },
      {
        username: "ada.stitches",
        display_name: "Ada Stitches",
        avatar_url: null,
        verified: false,
        is_designer: true,
        meta: null,
        viewer_follows: false,
      },
    ],
  }),
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account: { username: "kiki.adeyemi" } }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn() }),
}));

import { FeedSidebar } from "./FeedSidebar";
import { ToastProvider } from "../toast-context";

describe("FeedSidebar suggested designers", () => {
  it("shows the photo, or the default silhouette when the designer has none", () => {
    render(
      <ToastProvider>
        <FeedSidebar onUnfollow={vi.fn()} hideFreshness />
      </ToastProvider>,
    );
    expect(screen.getByAltText("tunde.o").getAttribute("src")).toContain(
      encodeURIComponent("https://img.example/tunde.jpg"),
    );
    expect(
      screen
        .getByRole("img", { name: "ada.stitches" })
        .querySelector("[data-default-avatar]"),
    ).not.toBeNull();
  });
});
