// The 404 and the error page lead home by session: a signed-in visitor back
// to their feed, anyone else to the landing page, never out of the app.
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import NotFound from "@/app/not-found";
import ErrorPage from "@/app/error";

let status = "signed_out";
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => ({ status }) }));
const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));

const PAGES = [
  { name: "404", link: "Back to Apparule", render: () => <NotFound /> },
  {
    name: "error page",
    link: "Back Home",
    render: () => (
      <ErrorPage error={new Error("probe")} reset={() => undefined} />
    ),
  },
];

describe.each(PAGES)("the $name", ({ link, render: page }) => {
  it("leads a signed-in visitor back to the feed", () => {
    status = "signed_in";
    render(page());
    expect(screen.getByRole("link", { name: link })).toHaveAttribute(
      "href",
      "/dashboard",
    );
  });

  it("a tap while the session restores waits, then goes to the feed", async () => {
    status = "loading";
    push.mockClear();
    const view = render(page());
    await userEvent.click(screen.getByRole("link", { name: link }));
    expect(push).not.toHaveBeenCalled();
    status = "signed_in";
    view.rerender(page());
    expect(push).toHaveBeenCalledWith("/dashboard");
  });

  it("leads anyone else to the landing page", () => {
    status = "signed_out";
    render(page());
    expect(screen.getByRole("link", { name: link })).toHaveAttribute(
      "href",
      "/",
    );
  });
});
