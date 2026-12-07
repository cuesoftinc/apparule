import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import type { Report } from "@/models";
import { ModerationView } from "./ModerationView";

const showToast = vi.fn();
const reload = vi.fn();
const act = vi.fn();
let search = "";
let queue: {
  reports: Report[];
  loading: boolean;
  error: string | null;
  forbidden: boolean;
};

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useSearchParams: () => new URLSearchParams(search),
  useRouter: () => ({ push }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("@/controllers/use-moderation", () => ({
  useModeration: () => ({ ...queue, reload, act }),
}));

const ago = (hours: number) =>
  new Date(Date.now() - hours * 3_600_000).toISOString();

function report(id: string, overrides: Partial<Report> = {}): Report {
  return {
    id,
    reporter: { id: "acc-ada", username: "ada.obi" },
    subject_kind: "post",
    subject_id: `post-${id}`,
    subject_preview: {
      text: "Ceremonial robe set",
      thumb_url: "/demo/outfit-w17.jpg",
      author_username: "kola.studio",
      author_city: "Lagos",
      author_prior_actions: 0,
      subject_title: "Ankara Suit",
      price_cents: 14_200_000,
      currency: "NGN",
      fits_you: true,
    },
    reason: "other",
    detail: "Misleading price: the price shown does not match the quote",
    status: "open",
    report_count: 3,
    action: null,
    actioned_by: null,
    actioned_at: null,
    created_at: ago(2),
    ...overrides,
  };
}

const OPEN_LOOK = report("rep-look");
const OPEN_ACCOUNT = report("rep-acct", {
  subject_kind: "account",
  subject_id: "fastfabrics",
  subject_preview: {
    text: "",
    thumb_url: null,
    author_username: "fastfabrics",
    author_prior_actions: 1,
  },
  reason: "spam",
  detail: "Spam messages: unsolicited DMs",
  report_count: 5,
  created_at: ago(5),
});
const DONE = report("rep-done", {
  subject_kind: "comment",
  subject_preview: {
    text: "Knockoffs",
    thumb_url: null,
    author_username: "tola.mak",
    subject_title: "Aso Oke Set",
  },
  reason: "counterfeit",
  detail: null,
  status: "actioned",
  action: "hide_post",
  actioned_by: { id: "m", username: "mod.sarah" },
  actioned_at: ago(30),
  created_at: ago(40),
});

beforeEach(() => {
  showToast.mockReset();
  reload.mockReset();
  act.mockReset();
  search = "";
  queue = {
    reports: [OPEN_LOOK, OPEN_ACCOUNT, DONE],
    loading: false,
    error: null,
    forbidden: false,
  };
});

describe("ModerationView list", () => {
  it("lists open reports with the count in the tab and the first one open beside it", () => {
    render(<ModerationView />);
    expect(screen.getByRole("tab", { name: "Open · 2" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(screen.getByRole("tab", { name: "Actioned" })).toBeInTheDocument();
    const rows = screen.getAllByTestId("queue-row");
    expect(rows.map((r) => r.textContent)).toEqual([
      "Look by kola.studioMisleading price · 3 reports · 2h",
      "Account @fastfabricsSpam messages · 5 reports · 5h",
    ]);
    expect(rows[0]).toHaveAttribute("aria-current", "true");
    expect(screen.getByTestId("report-detail")).toBeInTheDocument();
    expect(screen.getByText("Reported Look")).toBeInTheDocument();
  });

  it("the address picks the report on show", () => {
    search = "report=rep-acct";
    render(<ModerationView />);
    expect(screen.getByText("Reported Account")).toBeInTheDocument();
    expect(screen.getAllByTestId("queue-row")[1]).toHaveAttribute(
      "aria-current",
      "true",
    );
    expect(screen.getAllByTestId("queue-row")[1].getAttribute("href")).toBe(
      "/dashboard/admin/moderation?report=rep-acct",
    );
  });

  it("Actioned shows what moderation did", () => {
    render(<ModerationView />);
    fireEvent.click(screen.getByRole("tab", { name: "Actioned" }));
    const rows = screen.getAllByTestId("queue-row");
    expect(rows).toHaveLength(1);
    expect(rows[0]).toHaveTextContent("Comment on Aso Oke Set");
    expect(rows[0]).toHaveTextContent("Counterfeit · Hidden · 1d");
    expect(screen.getByTestId("report-aftermath")).toHaveTextContent(
      "Comment hidden.",
    );
  });
});

describe("ModerationView states", () => {
  it("loading is a skeleton with no tabs", () => {
    queue = { ...queue, reports: [], loading: true };
    render(<ModerationView />);
    expect(screen.getByRole("status", { name: "Loading" })).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(screen.queryByRole("tablist")).toBeNull();
    expect(screen.queryByTestId("report-detail")).toBeNull();
  });

  it("an empty queue says so", () => {
    queue = { ...queue, reports: [] };
    render(<ModerationView />);
    expect(screen.getByText("No open reports")).toBeInTheDocument();
    expect(screen.getByText("New reports show up here.")).toBeInTheDocument();
  });

  it("an error offers Try Again", () => {
    queue = { ...queue, reports: [], error: "boom" };
    render(<ModerationView />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t load the queue",
    );
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("a non-staff account sees no access and no queue", () => {
    queue = { ...queue, reports: [], forbidden: true };
    render(<ModerationView />);
    expect(
      screen.getByText("Moderation is for Apparule staff"),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Sign in with a staff account to review reports."),
    ).toBeInTheDocument();
    expect(screen.queryByTestId("moderation-queue")).toBeNull();
  });
});

describe("ModerationView actions", () => {
  it("a look gets Hide Post, Suspend Account and Dismiss", () => {
    render(<ModerationView />);
    const actions = screen.getByTestId("report-actions");
    expect(
      within(actions)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["Hide Post", "Suspend Account", "Dismiss"]);
    expect(screen.getByText("Reporter Context")).toBeInTheDocument();
    expect(
      screen.getByText("ada.obi and 2 others · first report 2h ago"),
    ).toBeInTheDocument();
    expect(
      screen.getByText("kola.studio · Lagos · no earlier actions"),
    ).toBeInTheDocument();
    expect(screen.getByText("Report opened")).toBeInTheDocument();
  });

  it("an account has no Hide control, Suspend Account leads", () => {
    search = "report=rep-acct";
    render(<ModerationView />);
    expect(
      within(screen.getByTestId("report-actions"))
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["Suspend Account", "Dismiss"]);
  });

  it("Hide Post acts and says it was hidden", async () => {
    act.mockResolvedValue({
      ...OPEN_LOOK,
      status: "actioned",
      action: "hide_post",
    });
    render(<ModerationView />);
    fireEvent.click(screen.getByRole("button", { name: "Hide Post" }));
    await waitFor(() =>
      expect(act).toHaveBeenCalledWith("rep-look", "hide_post"),
    );
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "success",
        message: "Post hidden",
      }),
    );
  });

  it("Dismiss and Suspend Account send their own actions", async () => {
    act.mockResolvedValue({
      ...OPEN_LOOK,
      status: "dismissed",
      action: "dismiss",
    });
    render(<ModerationView />);
    fireEvent.click(screen.getByRole("button", { name: "Dismiss" }));
    await waitFor(() =>
      expect(act).toHaveBeenCalledWith("rep-look", "dismiss"),
    );
    fireEvent.click(screen.getByRole("button", { name: "Suspend Account" }));
    await waitFor(() =>
      expect(act).toHaveBeenCalledWith("rep-look", "suspend_account"),
    );
  });

  it("a failed action toasts an error and keeps the buttons", async () => {
    act.mockRejectedValue(new Error("nope"));
    render(<ModerationView />);
    fireEvent.click(screen.getByRole("button", { name: "Hide Post" }));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Action failed — try again",
      }),
    );
    expect(screen.getByRole("button", { name: "Hide Post" })).toBeEnabled();
  });
});
