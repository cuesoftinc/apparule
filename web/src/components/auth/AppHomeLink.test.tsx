// The 404 and the error page lead home by session: a signed-in visitor back
// to their feed, anyone else to the landing page, never out of the app.
import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import NotFound from "@/app/not-found";
import ErrorPage from "@/app/error";

let status = "signed_out";
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => ({ status }) }));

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

  it("leads anyone else to the landing page", () => {
    status = "signed_out";
    render(page());
    expect(screen.getByRole("link", { name: link })).toHaveAttribute(
      "href",
      "/",
    );
  });
});
