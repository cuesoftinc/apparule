import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import type { InstanceRequest } from "@/models";
import { CloudRequestView } from "./CloudRequestView";

const showToast = vi.fn();
const reload = vi.fn();
const request = vi.fn();
const push = vi.fn();
let cloud: {
  requests: InstanceRequest[];
  loading: boolean;
  error: boolean;
  consentRequired: boolean;
  sending: boolean;
};

vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("@/controllers/use-cloud-requests", () => ({
  useCloudRequests: () => ({ ...cloud, reload, request }),
}));

const ago = (hours: number) =>
  new Date(Date.now() - hours * 3_600_000).toISOString();

const ACTIVE: InstanceRequest = {
  id: "i1",
  status: "active",
  notes: "A private instance for the studio",
  instance_url: "https://studio.example.com",
  staff_note: "Welcome aboard",
  created_at: ago(30),
  updated_at: ago(2),
};
const QUEUED: InstanceRequest = {
  id: "i2",
  status: "queued",
  notes: "",
  instance_url: "",
  staff_note: "",
  created_at: ago(1),
  updated_at: ago(1),
};

beforeEach(() => {
  showToast.mockReset();
  reload.mockReset();
  push.mockReset();
  request.mockReset();
  request.mockResolvedValue("sent");
  cloud = {
    requests: [QUEUED, ACTIVE],
    loading: false,
    error: false,
    consentRequired: false,
    sending: false,
  };
});

describe("CloudRequestView", () => {
  it("lists the requests with their status, address and the team's note", () => {
    render(<CloudRequestView />);
    const rows = screen.getAllByTestId("cloud-request");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Queued");
    expect(rows[1]).toHaveTextContent("Active");
    expect(rows[1]).toHaveTextContent("From the team: Welcome aboard");
    expect(
      screen.getByRole("link", { name: "https://studio.example.com" }),
    ).toHaveAttribute("href", "https://studio.example.com");
  });

  it("sends the notes and says so", async () => {
    render(<CloudRequestView />);
    fireEvent.change(screen.getByRole("textbox", { name: "Notes" }), {
      target: { value: "  Four seats  " },
    });
    fireEvent.click(
      screen.getByRole("button", { name: "Request an Instance" }),
    );
    await waitFor(() => expect(request).toHaveBeenCalledWith("Four seats"));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "success",
        message: "Request sent. We will tell you when it changes.",
      }),
    );
    expect(screen.getByRole("textbox", { name: "Notes" })).toHaveValue("");
  });

  it("a failed send keeps the notes and shows an error", async () => {
    request.mockResolvedValue("failed");
    render(<CloudRequestView />);
    fireEvent.change(screen.getByRole("textbox", { name: "Notes" }), {
      target: { value: "Four seats" },
    });
    fireEvent.click(
      screen.getByRole("button", { name: "Request an Instance" }),
    );
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn’t send the request — try again.",
      }),
    );
    expect(screen.getByRole("textbox", { name: "Notes" })).toHaveValue(
      "Four seats",
    );
  });

  it("missing consent points at Privacy and Consent instead of the form", () => {
    cloud = { ...cloud, consentRequired: true };
    render(<CloudRequestView />);
    expect(screen.getByText("Accept the terms first")).toBeInTheDocument();
    expect(screen.queryByRole("textbox", { name: "Notes" })).toBeNull();
    fireEvent.click(
      screen.getByRole("button", { name: "Privacy and Consent" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/settings/privacy");
  });

  it("loading is a skeleton", () => {
    cloud = { ...cloud, requests: [], loading: true };
    render(<CloudRequestView />);
    expect(screen.getByRole("status", { name: "Loading" })).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(screen.queryAllByTestId("cloud-request")).toHaveLength(0);
  });

  it("no requests yet says so", () => {
    cloud = { ...cloud, requests: [] };
    render(<CloudRequestView />);
    expect(
      screen.getByText(
        "No requests yet. Your requests and their status show up here.",
      ),
    ).toBeInTheDocument();
  });

  it("an error offers Try Again", () => {
    cloud = { ...cloud, requests: [], error: true };
    render(<CloudRequestView />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t load your requests",
    );
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalledTimes(1);
  });
});
