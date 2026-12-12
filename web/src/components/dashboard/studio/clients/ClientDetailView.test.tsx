// The client page: a client the API cannot find says so and leads back to the book.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const push = vi.fn();
const useClient = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn() }),
}));
vi.mock("@/controllers/use-client-book", () => ({
  useClient: () => useClient(),
}));
vi.mock("@/controllers/use-capture", () => ({
  useCapture: () => ({ pending: null }),
}));
vi.mock("@/controllers/use-units", () => ({
  useUnits: () => ({ system: "metric" }),
}));
vi.mock("../../toast-context", () => ({
  useToasts: () => ({ showToast: vi.fn() }),
}));

import { ClientDetailView } from "./ClientDetailView";

const state = (over: Record<string, unknown> = {}) => ({
  detail: null,
  loading: false,
  error: true,
  notFound: false,
  reload: vi.fn(),
  ...over,
});

describe("ClientDetailView", () => {
  beforeEach(() => {
    push.mockReset();
    useClient.mockReset();
  });

  it("a missing client says it is not available and leads back to the book", async () => {
    useClient.mockReturnValue(state({ notFound: true }));
    render(<ClientDetailView clientId="nobody" />);
    expect(screen.getByText("This client isn’t available")).toBeInTheDocument();
    expect(screen.queryByText("Couldn’t load this client")).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to Clients" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/studio/clients");
  });

  it("any other failure keeps the retry state", () => {
    useClient.mockReturnValue(state());
    render(<ClientDetailView clientId="c1" />);
    expect(screen.getByText("Couldn’t load this client")).toBeInTheDocument();
    expect(screen.queryByText("This client isn’t available")).toBeNull();
  });
});
