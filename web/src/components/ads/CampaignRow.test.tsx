import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { CampaignRow } from "./CampaignRow";
import { fixtureCampaign } from "./fixtures";

describe("CampaignRow", () => {
  it("shows the name, the status and the spend, and links to the campaign", () => {
    render(
      <CampaignRow
        campaign={fixtureCampaign}
        href="/dashboard/ads/camp-ankara-suit"
      />,
    );
    const link = screen.getByRole("link");
    expect(link).toHaveAttribute("href", "/dashboard/ads/camp-ankara-suit");
    expect(screen.getByText("Ankara Suit Promotion")).toBeInTheDocument();
    expect(screen.getByText("Active")).toBeInTheDocument();
    expect(screen.getByText("₦8,400 of ₦12,500")).toBeInTheDocument();
  });

  it("a scheduled campaign names its start day instead of its spend", () => {
    render(
      <CampaignRow
        campaign={{
          ...fixtureCampaign,
          status: "scheduled",
          starts_at: "2026-12-10T09:00:00.000Z",
        }}
        href="/x"
      />,
    );
    expect(screen.getByText("Starts 10 Dec")).toBeInTheDocument();
  });

  it("marks the open campaign and has hover and pressed states and a pointer", () => {
    render(<CampaignRow campaign={fixtureCampaign} href="/x" selected />);
    const link = screen.getByRole("link");
    expect(link).toHaveAttribute("aria-current", "true");
    expect(link).toHaveClass(
      "cursor-pointer",
      "hover:bg-hover",
      "active:bg-pressed",
    );
  });

  it("a campaign with no picture shows a placeholder, not a broken image", () => {
    render(
      <CampaignRow
        campaign={{
          ...fixtureCampaign,
          creative: { kind: "promoted_post", post_id: "p" },
        }}
        href="/x"
      />,
    );
    expect(screen.queryByRole("img")).not.toBeInTheDocument();
  });
});
