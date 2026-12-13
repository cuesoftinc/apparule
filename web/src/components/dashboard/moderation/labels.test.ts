import { describe, expect, it } from "vitest";
import type { Report } from "@/models";
import {
  aftermath,
  auditTrail,
  authorLine,
  detailHeading,
  reasonLabel,
  reporterLine,
  rowMeta,
  rowTitle,
} from "./labels";

const NOW = new Date("2026-12-04T16:02:00Z");

function report(overrides: Partial<Report> = {}): Report {
  return {
    id: "rep-1",
    reporter: { id: "acc-ada", username: "ada.obi" },
    subject_kind: "post",
    subject_id: "post-1",
    subject_preview: {
      text: "Ankara suit",
      thumb_url: "/demo/outfit-w17.jpg",
      author_username: "kola.studio",
      author_city: "Lagos",
      author_prior_actions: 0,
    },
    reason: "other",
    detail: "Misleading price: the price shown does not match the quote",
    status: "open",
    report_count: 3,
    action: null,
    actioned_by: null,
    actioned_at: null,
    created_at: "2026-12-04T14:02:00Z",
    ...overrides,
  };
}

describe("queue wording", () => {
  it("titles a row by what was reported", () => {
    expect(rowTitle(report())).toBe("Look by kola.studio");
    expect(
      rowTitle(
        report({
          subject_kind: "account",
          subject_preview: {
            text: "",
            thumb_url: null,
            author_username: "fastfabrics",
          },
        }),
      ),
    ).toBe("Account @fastfabrics");
    expect(
      rowTitle(
        report({
          subject_kind: "comment",
          subject_preview: {
            text: "x",
            thumb_url: null,
            author_username: "e",
            subject_title: "Ankara Maxi Skirt Set",
          },
        }),
      ),
    ).toBe("Comment on Ankara Maxi Skirt Set");
  });

  it("reads the reason from the detail's lead, else the reason's name", () => {
    expect(reasonLabel(report())).toBe("Misleading price");
    expect(reasonLabel(report({ reason: "harassment", detail: null }))).toBe(
      "Harassment",
    );
    expect(
      reasonLabel(report({ reason: "spam", detail: "Reads like an ad." })),
    ).toBe("Spam");
  });

  it("meta shows reasons, count and age; one report is singular", () => {
    expect(rowMeta(report(), NOW)).toBe("Misleading price · 3 reports · 2h");
    expect(rowMeta(report({ report_count: 1 }), NOW)).toBe(
      "Misleading price · 1 report · 2h",
    );
  });

  it("an answered row says what was done instead of the count", () => {
    const done = report({
      status: "actioned",
      action: "hide_post",
      actioned_by: { id: "m", username: "mod.sarah" },
      actioned_at: "2026-12-04T15:02:00Z",
    });
    expect(rowMeta(done, NOW)).toBe("Misleading price · Hidden · 1h");
  });

  it("the context lines name the reporters and the author's record", () => {
    expect(reporterLine(report(), NOW)).toBe(
      "ada.obi and 2 others · first report 2h ago",
    );
    expect(reporterLine(report({ report_count: 1 }), NOW)).toBe(
      "ada.obi · first report 2h ago",
    );
    expect(reporterLine(report({ report_count: 2 }), NOW)).toContain(
      "and 1 other ·",
    );
    expect(authorLine(report())).toBe(
      "kola.studio · Lagos · no earlier actions",
    );
    expect(
      authorLine(
        report({
          subject_preview: {
            text: "",
            thumb_url: null,
            author_username: "x",
            author_prior_actions: 2,
          },
        }),
      ),
    ).toBe("x · 2 earlier actions");
  });

  it("headings follow the subject", () => {
    expect(detailHeading(report())).toBe("Reported Look");
    expect(detailHeading(report({ subject_kind: "account" }))).toBe(
      "Reported Account",
    );
  });
});

describe("audit trail and aftermath", () => {
  it("an open report has one entry, an answered one adds who did what", () => {
    expect(auditTrail(report())).toEqual([
      { title: "Report opened", stamp: "4 Dec 2026, 14:02" },
    ]);
    const done = report({
      status: "actioned",
      action: "hide_post",
      actioned_by: { id: "m", username: "mod.sarah" },
      actioned_at: "2026-12-04T15:30:00Z",
    });
    expect(auditTrail(done)).toEqual([
      { title: "Report opened", stamp: "4 Dec 2026, 14:02" },
      { title: "Post hidden by mod.sarah", stamp: "4 Dec 2026, 15:30" },
    ]);
  });

  it("each action says what happened", () => {
    expect(aftermath("hide_post", report())).toBe(
      "Post hidden. The designer was told why and can ask for a review.",
    );
    expect(aftermath("hide_post", report({ subject_kind: "comment" }))).toMatch(
      /^Comment hidden\./,
    );
    expect(aftermath("suspend_account", report())).toMatch(
      /^Account suspended\./,
    );
    expect(aftermath("dismiss", report())).toBe(
      "Report dismissed. The reporters were not told.",
    );
  });
});
