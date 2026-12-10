// A session that ends under the open dashboard clears auth and returns to
// sign-in on the same page; unsaved composer photos are warned about first.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const auth = vi.hoisted(() => ({
  status: "signed_in" as "signed_in" | "signed_out" | "loading",
  signOut: vi.fn(() => Promise.resolve()),
}));
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => auth }));

import { SessionExpiryGuard } from "./SessionExpiryGuard";
import { SESSION_EXPIRED } from "@/lib/api";
import { takeSignInLocation } from "@/lib/session-expiry";
import { registerUnsavedWork } from "@/lib/unsaved-work";

const expire = () =>
  act(() => void window.dispatchEvent(new Event(SESSION_EXPIRED)));

beforeEach(() => {
  auth.status = "signed_in";
  auth.signOut.mockClear();
  window.history.replaceState(null, "", "/dashboard/orders/o1?tab=thread");
  takeSignInLocation();
});
afterEach(() => takeSignInLocation());

describe("SessionExpiryGuard", () => {
  it("signs out at once and keeps the page for sign-in when nothing is unsaved", () => {
    render(<SessionExpiryGuard />);
    expire();
    expect(auth.signOut).toHaveBeenCalledTimes(1);
    expect(takeSignInLocation()).toBe(
      "/signin?next=%2Fdashboard%2Forders%2Fo1%3Ftab%3Dthread",
    );
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
  });

  it("warns first when the composer holds photos, then keeps the draft and signs out", async () => {
    const save = vi.fn();
    const done = registerUnsavedWork("composer", save);
    render(<SessionExpiryGuard />);
    expire();
    expect(auth.signOut).not.toHaveBeenCalled();
    expect(screen.getByRole("dialog")).toBeInTheDocument();
    expect(screen.getByText("Your session ended")).toBeInTheDocument();
    expect(
      screen.getByText(/photos in your composer are not saved/),
    ).toBeInTheDocument();

    await userEvent.click(screen.getByRole("button", { name: "Sign In" }));
    expect(save).toHaveBeenCalledTimes(1);
    expect(auth.signOut).toHaveBeenCalledTimes(1);
    expect(takeSignInLocation()).toContain("/signin?next=");
    done();
  });

  it("ignores an ended session when nobody is signed in", () => {
    auth.status = "signed_out";
    render(<SessionExpiryGuard />);
    expire();
    expect(auth.signOut).not.toHaveBeenCalled();
    expect(takeSignInLocation()).toBe("/signin");
  });

  it("stops listening once unmounted", () => {
    const { unmount } = render(<SessionExpiryGuard />);
    unmount();
    expire();
    expect(auth.signOut).not.toHaveBeenCalled();
  });
});
