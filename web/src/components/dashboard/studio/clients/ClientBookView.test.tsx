// The client book page (R21): loading rows that match the loaded rows (R35),
// the rows, search, sort, the empty states and the designers-only state.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";
import type { Client } from "@/models/entities/client-book";
import { ToastProvider } from "../../toast-context";
import { stubIntersection } from "@/components/ui/test-intersection";

const useClientList = vi.fn();
const push = vi.fn();
let designer = true;

vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "authenticated",
    account: { username: "amara", designer: { enabled: designer } },
  }),
}));
vi.mock("@/controllers/use-client-book", () => ({
  useClientList: () => useClientList(),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn() }),
}));
vi.mock("@/models/repositories/clients-repo", () => ({
  clientsRepo: { create: vi.fn().mockResolvedValue({ id: "new" }) },
}));

import { ClientBookView } from "./ClientBookView";
import { ClientRow, ClientRowsSkeleton } from "./ClientRow";

const client = (over: Partial<Client>): Client => ({
  id: "c1",
  name: "Zainab Bello",
  contact: "+234 803 555 0142",
  notes: "",
  template: "women",
  origin: "manual",
  share: null,
  consent: null,
  measured_at: null,
  session_count: 0,
  order_count: 0,
  created_at: "2026-11-01T00:00:00Z",
  updated_at: "2026-11-01T00:00:00Z",
  ...over,
});

const state = (over: Record<string, unknown> = {}) => ({
  query: "",
  setQuery: vi.fn(),
  sort: "name",
  setSort: vi.fn(),
  items: [],
  loading: false,
  refreshing: false,
  error: false,
  searching: false,
  hasMore: false,
  loadingMore: false,
  loadMoreFailed: false,
  loadMore: vi.fn(),
  reload: vi.fn(),
  ...over,
});

const view = () =>
  render(
    <ToastProvider>
      <ClientBookView />
    </ToastProvider>,
  );

beforeEach(() => {
  designer = true;
  push.mockReset();
  useClientList.mockReset().mockReturnValue(state());
});

describe("loading", () => {
  it("draws the loaded row's shape, so nothing changes when the clients arrive", () => {
    useClientList.mockReturnValue(state({ loading: true }));
    view();
    const skeleton = screen.getByTestId("clients-loading");
    const loaded = render(<ClientRow client={client({})} />).container;
    const rows = within(skeleton).getAllByRole("listitem", { hidden: true });
    expect(rows).toHaveLength(7);
    const same = (el: Element) =>
      el.className
        .split(" ")
        .filter((c) => /^(min-h|px|py|gap|border)/.test(c))
        .sort();
    expect(same(rows[0]!)).toEqual(same(loaded.querySelector("a")!));
  });
});

describe("the book", () => {
  it("lists each client with their contact, measured date and orders", () => {
    useClientList.mockReturnValue(
      state({
        items: [
          client({}),
          client({
            id: "c2",
            name: "Kiki Adeyemi",
            contact: "",
            share: { status: "active" } as Client["share"],
            order_count: 2,
            measured_at: new Date(Date.now() - 3 * 86_400_000).toISOString(),
          }),
        ],
      }),
    );
    view();
    const rows = screen.getAllByTestId("client-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveAttribute("href", "/dashboard/studio/clients/c1");
    expect(within(rows[0]!).getByText("Not measured yet")).toBeInTheDocument();
    expect(within(rows[1]!).getByText("No contact saved")).toBeInTheDocument();
    expect(within(rows[1]!).getByText("Shared")).toBeInTheDocument();
    expect(within(rows[1]!).getByText("2 orders")).toBeInTheDocument();
    expect(
      within(rows[1]!).getByText("Measured 3 days ago"),
    ).toBeInTheDocument();
  });

  it("types into the search and says when nothing matches", () => {
    const setQuery = vi.fn();
    useClientList.mockReturnValue(
      state({ setQuery, query: "zz", searching: true }),
    );
    view();
    expect(screen.getByText("No clients found")).toBeInTheDocument();
    fireEvent.change(
      screen.getByRole("searchbox", { name: "Search clients" }),
      {
        target: { value: "zain" },
      },
    );
    expect(setQuery).toHaveBeenCalledWith("zain");
    fireEvent.click(screen.getByRole("button", { name: "Clear Search" }));
    expect(setQuery).toHaveBeenLastCalledWith("");
  });

  it("offers the first client when the book is empty", () => {
    view();
    expect(screen.getByText("No clients yet")).toBeInTheDocument();
    fireEvent.click(
      screen.getAllByRole("button", { name: "Add Client" }).at(-1)!,
    );
    expect(screen.getByTestId("client-form-dialog")).toBeInTheDocument();
  });

  it("retries a failed load", () => {
    const reload = vi.fn();
    useClientList.mockReturnValue(state({ error: true, reload }));
    view();
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalled();
  });

  it("is for designers only", () => {
    designer = false;
    view();
    expect(screen.getByText("Designers only")).toBeInTheDocument();
    expect(screen.queryByTestId("add-client")).toBeNull();
  });
});

describe("more clients", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("asks for the next page as the end of the list scrolls in", async () => {
    const watch = stubIntersection();
    const loadMore = vi.fn();
    useClientList.mockReturnValue(
      state({ items: [client({})], hasMore: true, loadMore }),
    );
    view();
    await watch.enter();
    expect(loadMore).toHaveBeenCalledTimes(1);
  });

  it("draws the next page's rows while it loads", () => {
    stubIntersection();
    useClientList.mockReturnValue(
      state({ items: [client({})], hasMore: true, loadingMore: true }),
    );
    view();
    expect(screen.getByTestId("clients-loading-more")).toBeInTheDocument();
  });

  it("a failed page shows Try Again, which asks for it again", () => {
    stubIntersection();
    const loadMore = vi.fn();
    useClientList.mockReturnValue(
      state({
        items: [client({})],
        hasMore: true,
        loadMoreFailed: true,
        loadMore,
      }),
    );
    view();
    fireEvent.click(screen.getByTestId("clients-footer-retry"));
    expect(loadMore).toHaveBeenCalledTimes(1);
  });
});

describe("adding a client", () => {
  it("needs a name, then opens the new client's page", async () => {
    view();
    fireEvent.click(screen.getAllByRole("button", { name: "Add Client" })[0]!);
    const dialog = screen.getByTestId("client-form-dialog");
    fireEvent.click(within(dialog).getByTestId("client-save"));
    expect(
      await within(dialog).findByText("Add the client’s name"),
    ).toBeInTheDocument();
    fireEvent.change(within(dialog).getByLabelText("Name"), {
      target: { value: "Dayo Martins" },
    });
    fireEvent.click(within(dialog).getByTestId("client-save"));
    await vi.waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/studio/clients/new"),
    );
  });
});

describe("the skeleton", () => {
  it("is busy and names what loads", () => {
    render(<ClientRowsSkeleton count={3} />);
    expect(screen.getByLabelText("Loading clients")).toHaveAttribute(
      "aria-busy",
      "true",
    );
  });
});
