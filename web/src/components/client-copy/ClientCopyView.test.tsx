// The client's page behind the link of their copy: the values it was sent
// with, how long it works, Stop Receiving Copies, and a plain notice for a
// stopped, expired or unknown link.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { ClientCopy } from "@/models/entities/client-book";

const copyLink = vi.fn();
const stopCopies = vi.fn();
vi.mock("@/models/repositories/clients-repo", () => ({
  clientsRepo: {
    copyLink: (token: string) => copyLink(token),
    stopCopies: (token: string) => stopCopies(token),
  },
}));

import { ClientCopyView } from "./ClientCopyView";

function copy(state: ClientCopy["state"]): ClientCopy {
  return {
    state,
    client_name: "Zainab Bello",
    designer: { username: "amara", display_name: "Amara Atelier" },
    expires_at: "2026-12-25T10:00:00Z",
    measured_at: "2026-12-11T10:00:00Z",
    measurements:
      state === "open"
        ? [
            { name: "waist", value_cm: 72.4, less_certain: true },
            { name: "hip", value_cm: 98 },
          ]
        : [],
  };
}

beforeEach(() => {
  copyLink.mockReset();
  stopCopies.mockReset();
  window.localStorage.setItem("apparule.unit_system", "metric");
});

describe("ClientCopyView", () => {
  it("shows who took the measurements and the values, then stops copies", async () => {
    copyLink.mockResolvedValue(copy("open"));
    stopCopies.mockResolvedValue(copy("stopped"));
    render(<ClientCopyView token="t1" />);

    expect(
      await screen.findByRole("heading", { name: "Your Measurements" }),
    ).toBeInTheDocument();
    expect(copyLink).toHaveBeenCalledWith("t1");
    expect(
      screen.getByText(
        "Amara Atelier took these measurements for you on Apparule.",
      ),
    ).toBeInTheDocument();
    expect(screen.getByText("72.4 cm")).toBeInTheDocument();
    expect(screen.getAllByTestId("less-certain")).toHaveLength(1);
    expect(screen.getByTestId("less-certain-note")).toBeInTheDocument();

    await userEvent.click(
      screen.getByRole("button", { name: "Stop Receiving Copies" }),
    );
    expect(stopCopies).toHaveBeenCalledWith("t1");
    expect(
      await screen.findByRole("heading", { name: "Copies stopped" }),
    ).toBeInTheDocument();
    expect(screen.queryByText("72.4 cm")).not.toBeInTheDocument();
  });

  it("says plainly when a link is expired or not valid", async () => {
    copyLink.mockResolvedValueOnce(copy("expired"));
    const { unmount } = render(<ClientCopyView token="t2" />);
    expect(
      await screen.findByRole("heading", { name: "This link has expired" }),
    ).toBeInTheDocument();
    unmount();

    copyLink.mockRejectedValueOnce(new ApiError("not_found", "Not found", 404));
    render(<ClientCopyView token="t3" />);
    expect(
      await screen.findByRole("heading", { name: "This link is not valid" }),
    ).toBeInTheDocument();
  });
});
