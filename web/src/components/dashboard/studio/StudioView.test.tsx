import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "ready",
    account: { username: "amara", designer: { enabled: true } },
  }),
}));
vi.mock("@/controllers/use-capabilities", () => ({
  useCapability: () => true,
}));
vi.mock("@/components/create/CreatorsProvider", () => ({
  useCreators: () => ({ openReel: vi.fn() }),
}));

import { StudioView } from "./StudioView";

describe("StudioView", () => {
  it("links Sketch to 3D for a designer", () => {
    render(<StudioView />);
    expect(screen.getByRole("link", { name: /Sketch to 3D/ })).toHaveAttribute(
      "href",
      "/dashboard/designer/studio",
    );
  });
});
