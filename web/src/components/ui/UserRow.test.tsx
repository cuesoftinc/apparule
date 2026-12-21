import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { UserRow } from "./UserRow";

describe("UserRow (§8.2b, MI-7)", () => {
  it("Follow fires onFollow (gradient CTA)", async () => {
    const onFollow = vi.fn();
    render(
      <UserRow username="tunde.o" trailing="follow" onFollow={onFollow} />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(onFollow).toHaveBeenCalledOnce();
  });

  it("Following routes to the confirm path, never direct unfollow (MI-7)", async () => {
    const onFollowingTap = vi.fn();
    render(
      <UserRow
        username="amara.designs"
        trailing="following"
        onFollowingTap={onFollowingTap}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Following" }));
    expect(onFollowingTap).toHaveBeenCalledOnce();
  });
});
