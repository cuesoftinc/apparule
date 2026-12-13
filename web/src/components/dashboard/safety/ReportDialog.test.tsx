import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { ApiError } from "@/lib/api";
import { ReportDialog } from "./ReportDialog";

vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: { fileReport: vi.fn(), block: vi.fn() },
}));

const fileReport = vi.mocked(moderationRepo.fileReport);
const block = vi.mocked(moderationRepo.block);

const TARGET = {
  username: "atelier.zainab",
  name: "Atelier Zainab",
  location: "Lagos",
};

function setup(props: Partial<Parameters<typeof ReportDialog>[0]> = {}) {
  const onOpenChange = vi.fn();
  render(
    <ReportDialog
      open
      onOpenChange={onOpenChange}
      subject={{ kind: "post", id: "post-1" }}
      blockTarget={TARGET}
      {...props}
    />,
  );
  return { onOpenChange };
}

const pick = (name: string) =>
  fireEvent.click(screen.getByRole("radio", { name }));
const submit = (name = "Submit Report") =>
  fireEvent.click(screen.getByRole("button", { name }));

beforeEach(() => {
  fileReport.mockReset();
  block.mockReset();
});

describe("ReportDialog", () => {
  it("asks why, names the subject and keeps Submit Report off until a reason is picked", () => {
    setup();
    expect(
      screen.getByRole("dialog", { name: "Report Post" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        "Why are you reporting this post? Your report is private.",
      ),
    ).toBeInTheDocument();
    expect(screen.getAllByRole("radio").map((r) => r.textContent)).toEqual([
      "Not fashion",
      "Spam or scam",
      "Nudity or sexual content",
      "Hate or harassment",
      "Copied or stolen design",
      "Child Safety",
      "Something else",
    ]);
    expect(
      screen.getByRole("button", { name: "Submit Report" }),
    ).toBeDisabled();
    pick("Spam or scam");
    expect(screen.getByRole("button", { name: "Submit Report" })).toBeEnabled();
  });

  it.each([
    ["Spam or scam", "spam", undefined],
    ["Nudity or sexual content", "inappropriate", undefined],
    ["Hate or harassment", "harassment", undefined],
    ["Copied or stolen design", "intellectual_property", undefined],
    ["Child Safety", "minor_safety", undefined],
    ["Something else", "other", undefined],
    ["Not fashion", "other", "Not fashion"],
  ])("%s sends reason %s", async (label, reason, detail) => {
    fileReport.mockResolvedValue({} as never);
    setup();
    pick(label);
    submit();
    await waitFor(() =>
      expect(fileReport).toHaveBeenCalledWith("post", "post-1", reason, detail),
    );
    expect(await screen.findByText("Report sent")).toBeInTheDocument();
  });

  it("shows skeleton rows while it sends and offers nothing to press", () => {
    fileReport.mockReturnValue(new Promise(() => {}));
    setup();
    pick("Spam or scam");
    submit();
    expect(
      screen.getByRole("status", { name: "Sending your report" }),
    ).toBeInTheDocument();
    expect(screen.queryAllByRole("radio")).toHaveLength(0);
    expect(
      screen.getByRole("button", { name: "Submit Report" }),
    ).toBeDisabled();
  });

  it("a failed send says so, keeps the pick and sends again on Try Again", async () => {
    fileReport.mockRejectedValueOnce(new Error("offline"));
    setup();
    pick("Spam or scam");
    submit();
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t send your report",
    );
    expect(screen.getByRole("radio", { name: "Spam or scam" })).toBeChecked();
    fileReport.mockResolvedValueOnce({} as never);
    submit("Try Again");
    expect(await screen.findByText("Report sent")).toBeInTheDocument();
    expect(fileReport).toHaveBeenCalledTimes(2);
  });

  it("a 429 on a report says to slow down", async () => {
    fileReport.mockRejectedValueOnce(
      new ApiError("rate_limited", "Too many", 429, undefined, undefined, 600),
    );
    setup();
    pick("Spam or scam");
    submit();
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Couldn’t send your report");
    expect(alert).toHaveTextContent(
      "You’ve sent a lot of reports. Try again in a little while.",
    );
    expect(alert).not.toHaveTextContent("Check your connection");
  });

  it("Sent names the kind of subject and Done closes", async () => {
    fileReport.mockResolvedValue({} as never);
    const { onOpenChange } = setup({ subject: { kind: "story", id: "s1" } });
    expect(screen.getByRole("dialog", { name: "Report Story" })).toBeVisible();
    pick("Spam or scam");
    submit();
    expect(
      await screen.findByText(/We will review this story and let you know/),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Done" }));
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  it("Sent carries no Block action when no account stands behind the subject", async () => {
    fileReport.mockResolvedValue({} as never);
    setup({ blockTarget: null });
    pick("Spam or scam");
    submit();
    await screen.findByText("Report sent");
    expect(screen.queryByRole("button", { name: /^Block/ })).toBeNull();
  });

  it("an ad report adds Misleading ad", () => {
    setup({ subject: { kind: "ad", id: "ad-1" } });
    expect(screen.getAllByRole("radio")).toHaveLength(8);
    expect(
      screen.getByRole("radio", { name: "Child Safety" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("radio", { name: "Misleading ad" }),
    ).toBeInTheDocument();
  });

  it("Block {name} after Sent opens the confirm, and Block blocks the account", async () => {
    fileReport.mockResolvedValue({} as never);
    block.mockResolvedValue(undefined);
    const { onOpenChange } = setup();
    pick("Spam or scam");
    submit();
    await screen.findByText("Report sent");
    fireEvent.click(
      screen.getByRole("button", { name: "Block Atelier Zainab" }),
    );
    expect(
      await screen.findByRole("dialog", { name: "Block Atelier Zainab?" }),
    ).toBeInTheDocument();
    expect(screen.getByText("@atelier.zainab · Lagos")).toBeInTheDocument();
    fireEvent.click(
      screen.getByRole("button", { name: "Block Atelier Zainab" }),
    );
    // The report's subject is the block's source, for the staff signal.
    await waitFor(() =>
      expect(block).toHaveBeenCalledWith("atelier.zainab", {
        kind: "post",
        id: "post-1",
      }),
    );
    await waitFor(() => expect(onOpenChange).toHaveBeenCalledWith(false));
  });
});
