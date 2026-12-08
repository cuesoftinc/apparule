"use client";

// B7a — the staff moderation queue (Figma Web 12, flows/trust-safety.md §1):
// the list of reported subjects beside the open report at 880 px and wider;
// below that the list alone, and a row opens the report on its own screen.
// Loading, empty, error and no-access panels take the list's place.
import clsx from "clsx";
import { ChevronLeft, Shield } from "lucide-react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { useModeration } from "@/controllers/use-moderation";
import type { ModerationAction, ModerationActionInput } from "@/models";
import { StatePanel } from "../safety/StatePanel";
import { useToasts } from "../toast-context";
import {
  MODERATION_HOME,
  QueueHeader,
  QueueRows,
  QueueSkeleton,
  QueueTabs,
  type QueueTab,
} from "./QueueList";
import { ReportDetail } from "./ReportDetail";
import { actionPast } from "./labels";

export function ModerationView() {
  const { reports, loading, error, forbidden, reload, act } = useModeration();
  const { showToast } = useToasts();
  const param = useSearchParams().get("report");
  const [tab, setTab] = useState<QueueTab>("open");
  // The report just answered stays on show until another row or tab is picked.
  const [answeredId, setAnsweredId] = useState<string | null>(null);

  const open = reports.filter((r) => r.status === "open");
  const answered = reports.filter((r) => r.status !== "open");
  const listed = tab === "open" ? open : answered;
  const ready = !loading && !error && !forbidden;

  // The report on show: the one named in the address, else the first listed.
  const picked = reports.find((r) => r.id === (param ?? answeredId)) ?? null;
  const shown = ready ? (picked ?? listed[0] ?? null) : null;

  const onAct = async (
    action: ModerationAction,
    input?: ModerationActionInput,
  ) => {
    if (!shown) return;
    try {
      const done = await (input
        ? act(shown.id, action, input)
        : act(shown.id, action));
      setAnsweredId(done.id);
      showToast({ kind: "success", message: actionPast(action, done) });
    } catch {
      showToast({ kind: "error", message: "Action failed — try again" });
    }
  };

  return (
    <div
      data-testid="moderation-frame"
      className="mx-auto flex min-h-screen w-full max-w-[1200px] pb-28 min-[880px]:pb-0"
    >
      <section
        aria-label="Reports"
        className={clsx(
          "w-full shrink-0 min-[880px]:block min-[880px]:w-[360px] min-[880px]:border-r min-[880px]:border-border min-[1264px]:w-[420px]",
          param && ready ? "hidden" : "block",
        )}
      >
        <div className="min-[880px]:sticky min-[880px]:top-0 min-[880px]:max-h-screen min-[880px]:overflow-y-auto">
          <QueueHeader backHref="/dashboard/settings">
            {ready ? (
              <QueueTabs tab={tab} openCount={open.length} onChange={setTab} />
            ) : null}
          </QueueHeader>
          {loading ? (
            <QueueSkeleton />
          ) : forbidden ? (
            <StatePanel
              kind="denied"
              icon={Shield}
              title="Moderation is for Apparule staff"
              body="Sign in with a staff account to review reports."
              className="pt-12"
            />
          ) : error ? (
            <StatePanel
              kind="error"
              title="Couldn’t load the queue"
              body="Check your connection and try again."
              actionLabel="Try Again"
              onAction={() => void reload()}
              className="pt-12"
            />
          ) : listed.length === 0 ? (
            <StatePanel
              kind="empty"
              title={
                tab === "open" ? "No open reports" : "Nothing actioned yet"
              }
              body={
                tab === "open"
                  ? "New reports show up here."
                  : "Answered reports show up here."
              }
              className="pt-12"
            />
          ) : (
            <QueueRows reports={listed} selectedId={shown?.id ?? null} />
          )}
        </div>
      </section>
      <div
        className={clsx(
          "min-w-0 flex-1 min-[880px]:block",
          param && ready ? "block" : "hidden",
        )}
      >
        {shown ? (
          <>
            <div className="relative flex h-[67px] items-end justify-center pb-2.5 min-[880px]:hidden">
              <Link
                href={MODERATION_HOME}
                aria-label="Back to reports"
                className="absolute left-3 top-[26px] grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none"
              >
                <ChevronLeft size={24} aria-hidden />
              </Link>
              <h2 className="text-body-lg font-semibold text-text">Report</h2>
            </div>
            <ReportDetail key={shown.id} report={shown} onAct={onAct} />
          </>
        ) : null}
      </div>
    </div>
  );
}
