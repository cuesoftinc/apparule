// Live chat names wear the verified press and buyer badges (R122).
import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import type { LiveComment } from "@/models/entities/live";
import { RoomComments } from "./LiveRoom";

const line = (
  id: string,
  username: string,
  flags: { press_verified?: boolean; buyer_verified?: boolean } = {},
): LiveComment => ({
  id,
  author: {
    id: `acc-${username}`,
    username,
    display_name: `Name ${username}`,
    avatar_url: null,
    ...flags,
  },
  body: `hello from ${username}`,
  created_at: "2026-12-11T10:00:00Z",
});

describe("RoomComments badges", () => {
  it("draws a badge only by the names that hold one", () => {
    render(
      <RoomComments
        hostUsername="host"
        comments={[
          line("1", "ada", { press_verified: true }),
          line("2", "bo", { buyer_verified: true }),
          line("3", "cy"),
        ]}
      />,
    );
    const rows = screen.getAllByRole("listitem");
    expect(within(rows[0]).getByTestId("press-badge")).toBeInTheDocument();
    expect(within(rows[1]).getByTestId("buyer-badge")).toBeInTheDocument();
    expect(within(rows[2]).queryByTestId("role-badges")).toBeNull();
  });
});
