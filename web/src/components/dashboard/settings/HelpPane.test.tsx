// Help and Support inside the app: contact lines and links, with the deletion screen in the app.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import {
  DELETE_ACCOUNT_SCREEN,
  SUPPORT_EMAIL,
  SUPPORT_PHONES,
} from "@/lib/support";
import { push } from "./settings-test-utils";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));

import { HelpPane } from "./HelpPane";

describe("HelpPane", () => {
  it("links the email and every phone line without a new tab", () => {
    render(<HelpPane />);
    const mail = screen.getByRole("link", { name: /Email Us/ });
    expect(mail).toHaveAttribute("href", `mailto:${SUPPORT_EMAIL}`);
    expect(mail).not.toHaveAttribute("target");
    expect(screen.getAllByRole("link", { name: /Call Us/ })).toHaveLength(
      SUPPORT_PHONES.length,
    );
  });

  it("opens account deletion in the app and the notices in a new tab", () => {
    render(<HelpPane />);
    const deletion = screen.getByRole("link", { name: /Delete Your Account/ });
    expect(deletion).toHaveAttribute("href", DELETE_ACCOUNT_SCREEN);
    expect(deletion).not.toHaveAttribute("target");
    expect(screen.getByRole("link", { name: /Terms of Use/ })).toHaveAttribute(
      "target",
      "_blank",
    );
  });
});
