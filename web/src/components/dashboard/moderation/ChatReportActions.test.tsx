// The staff console's chat actions (ruling C115): a reported message is
// removed for everyone, a conversation or group report acts on the held lines
// staff pick and the member they pick, and Child Safety names its reason.
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import type { EvidenceLine, Report } from "@/models";
import { ReportDetail } from "./ReportDetail";
import { actionPast, aftermath, rowMeta, rowTitle } from "./labels";

const line = (
  id: string,
  sender: string | null,
  body: string | null,
  extra: Partial<EvidenceLine> = {},
): EvidenceLine => ({
  id,
  sender,
  kind: "text",
  body,
  reported: false,
  created_at: "2026-12-08T10:00:00Z",
  ...extra,
});

function chatReport(overrides: Partial<Report> = {}): Report {
  return {
    id: "rep-msg",
    reporter: { id: "acc-sam", username: "sam" },
    subject_kind: "message",
    subject_id: "m-2",
    subject_preview: {
      text: "Message held as evidence",
      thumb_url: null,
      author_username: "rita",
    },
    preview: {
      text: "Message held as evidence",
      author_username: "rita",
      messages: [
        line("m-1", "bob", "hello"),
        line("m-2", "rita", "send me a photo", { reported: true }),
        line("m-3", "rita", null, { kind: "image" }),
      ],
    },
    reason: "minor_safety",
    detail: null,
    status: "open",
    report_count: 1,
    action: null,
    actioned_by: null,
    actioned_at: null,
    created_at: "2026-12-08T10:05:00Z",
    ...overrides,
  };
}

const groupReport = (kind: "group" | "direct" = "group") =>
  chatReport({
    id: "rep-conv",
    subject_kind: "conversation",
    subject_id: "conv-1",
    subject_preview: {
      text: `Conversation held as evidence (${kind})`,
      thumb_url: null,
      author_username: null,
    },
    preview: {
      text: `Conversation held as evidence (${kind})`,
      author_username: null,
      conversation_kind: kind,
      messages: [
        line("m-1", "bob", "hello"),
        line("m-2", "rita", "send me a photo"),
        line("m-3", "rita", "now"),
      ],
    },
  });

const onAct = vi.fn();
const buttons = () =>
  within(screen.getByTestId("report-actions"))
    .getAllByRole("button")
    .map((b) => b.textContent);

beforeEach(() => {
  onAct.mockReset();
  onAct.mockResolvedValue(undefined);
});

describe("a reported message", () => {
  it("shows the held lines, the reported one marked, and the message actions", () => {
    render(<ReportDetail report={chatReport()} onAct={onAct} />);
    expect(screen.getByText("Reported Message")).toBeInTheDocument();
    const held = within(screen.getByTestId("held-messages"));
    expect(held.getByText("send me a photo")).toBeInTheDocument();
    expect(held.getByText("@rita · Reported")).toBeInTheDocument();
    expect(held.getByText("Photo")).toBeInTheDocument();
    expect(screen.getByText("Child Safety")).toBeInTheDocument();
    expect(buttons()).toEqual([
      "Remove Message",
      "Restrict for 7 Days",
      "Restrict for 30 Days",
      "Suspend Account",
      "Dismiss",
    ]);
    expect(screen.queryByTestId("member-picker")).toBeNull();
  });

  it("Remove Message and Restrict send their own actions", async () => {
    render(<ReportDetail report={chatReport()} onAct={onAct} />);
    fireEvent.click(screen.getByRole("button", { name: "Remove Message" }));
    await waitFor(() => expect(onAct).toHaveBeenCalledWith("remove_message"));
    fireEvent.click(
      screen.getByRole("button", { name: "Restrict for 30 Days" }),
    );
    await waitFor(() =>
      expect(onAct).toHaveBeenCalledWith("restrict_messaging", { days: 30 }),
    );
  });

  it("says what was done once answered, held lines still readable", () => {
    const done = chatReport({
      status: "actioned",
      action: "remove_message",
      actioned_by: { id: "s", username: "mod.sarah" },
      actioned_at: "2026-12-08T10:20:00Z",
    });
    render(<ReportDetail report={done} onAct={onAct} />);
    expect(screen.queryByTestId("report-actions")).toBeNull();
    expect(screen.getByTestId("report-aftermath")).toHaveTextContent(
      "Message removed for everyone in the chat.",
    );
    expect(
      screen.getByText("Message removed by mod.sarah"),
    ).toBeInTheDocument();
    expect(screen.getByText("send me a photo")).toBeInTheDocument();
  });
});

describe("a reported group", () => {
  it("keeps every action off until staff pick lines or a member", () => {
    render(<ReportDetail report={groupReport()} onAct={onAct} />);
    expect(screen.getByText("Reported Group")).toBeInTheDocument();
    expect(buttons()).toEqual([
      "Remove Messages",
      "Restrict for 7 Days",
      "Restrict for 30 Days",
      "Suspend Account",
      "Remove from Group",
      "Dismiss",
    ]);
    for (const name of [
      "Remove Messages",
      "Restrict for 7 Days",
      "Suspend Account",
      "Remove from Group",
    ])
      expect(screen.getByRole("button", { name })).toBeDisabled();
    expect(screen.getByRole("button", { name: "Dismiss" })).toBeEnabled();
    expect(
      within(screen.getByTestId("member-picker"))
        .getAllByRole("radio")
        .map((r) => r.textContent),
    ).toEqual(["@bob", "@rita"]);
  });

  it("removes the picked lines and acts on the picked member", async () => {
    render(<ReportDetail report={groupReport()} onAct={onAct} />);
    const lines = within(screen.getByTestId("held-messages"));
    fireEvent.click(lines.getByRole("button", { name: /send me a photo/ }));
    fireEvent.click(lines.getByRole("button", { name: /now/ }));
    fireEvent.click(lines.getByRole("button", { name: /hello/ }));
    fireEvent.click(lines.getByRole("button", { name: /hello/ }));
    expect(
      lines.getByRole("button", { name: /send me a photo/ }),
    ).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Remove Messages" }));
    await waitFor(() =>
      expect(onAct).toHaveBeenCalledWith("remove_message", {
        message_ids: ["m-2", "m-3"],
      }),
    );
    fireEvent.click(screen.getByRole("radio", { name: "@rita" }));
    expect(screen.getByRole("radio", { name: "@rita" })).toHaveAttribute(
      "aria-checked",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Remove from Group" }));
    await waitFor(() =>
      expect(onAct).toHaveBeenCalledWith("remove_member", { account: "rita" }),
    );
    fireEvent.click(
      screen.getByRole("button", { name: "Restrict for 7 Days" }),
    );
    await waitFor(() =>
      expect(onAct).toHaveBeenCalledWith("restrict_messaging", {
        days: 7,
        account: "rita",
      }),
    );
  });

  it("a one-to-one chat has no Remove from Group", () => {
    render(<ReportDetail report={groupReport("direct")} onAct={onAct} />);
    expect(screen.getByText("Reported Conversation")).toBeInTheDocument();
    expect(buttons()).not.toContain("Remove from Group");
  });
});

describe("chat report wording", () => {
  it("names Child Safety and every chat action", () => {
    const now = new Date("2026-12-08T11:05:00Z");
    expect(rowMeta(chatReport(), now)).toBe("Child Safety · 1 report · 1h");
    expect(rowTitle(chatReport())).toBe("Message from rita");
    expect(rowTitle(groupReport())).toBe("Reported group");
    expect(actionPast("remove_member", groupReport())).toBe(
      "Removed from the group",
    );
    expect(
      actionPast("restrict_messaging", chatReport({ action_days: 30 })),
    ).toBe("Messaging restricted for 30 days");
    expect(aftermath("remove_message", groupReport())).toBe(
      "Messages removed for everyone in the chat. Staff keep the held copy until its hold ends.",
    );
  });
});

describe("the other report kinds", () => {
  it.each([
    ["event", "Hide Event", "hide_event"],
    ["live", "End Live Stream", "cut_live"],
    ["ad", "Pause Ad", "pause_ad"],
  ] as const)("a %s report offers %s", async (kind, label, action) => {
    render(
      <ReportDetail
        report={chatReport({ subject_kind: kind, preview: null })}
        onAct={onAct}
      />,
    );
    expect(buttons()).toEqual([label, "Suspend Account", "Dismiss"]);
    fireEvent.click(screen.getByRole("button", { name: label }));
    await waitFor(() => expect(onAct).toHaveBeenCalledWith(action));
  });
});

describe("a reported live stream chat comment", () => {
  const liveComment = (over: Partial<Report> = {}) =>
    chatReport({
      subject_kind: "live",
      subject_id: "live_comment:lc-1",
      preview: null,
      ...over,
    });

  it("offers Hide Comment, never End Live Stream", async () => {
    render(<ReportDetail report={liveComment()} onAct={onAct} />);
    expect(buttons()).toEqual(["Hide Comment", "Suspend Account", "Dismiss"]);
    fireEvent.click(screen.getByRole("button", { name: "Hide Comment" }));
    await waitFor(() => expect(onAct).toHaveBeenCalledWith("hide_post"));
    expect(onAct).not.toHaveBeenCalledWith("cut_live");
  });

  it("says the comment was hidden once answered", () => {
    const done = liveComment({
      status: "actioned",
      action: "hide_post",
      actioned_by: { id: "s", username: "mod.sarah" },
      actioned_at: "2026-12-08T10:20:00Z",
    });
    expect(actionPast("hide_post", done)).toBe("Comment hidden");
    render(<ReportDetail report={done} onAct={onAct} />);
    expect(screen.getByTestId("report-aftermath")).toHaveTextContent(
      /^Comment hidden\./,
    );
  });
});
