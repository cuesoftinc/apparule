"use client";

// B7a — the staff moderation queue (Figma Web 12, flows/trust-safety.md §1):
// the list of reported subjects beside the open report at 880 px and wider;
// below that the list alone, and a row opens the report on its own screen.
// Loading, empty, error and no-access panels take the list's place.
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import clsx from "clsx";
import { ChevronLeft, Shield } from "@/components/icons";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";
import { useCapability } from "@/controllers/use-capabilities";
import { useModeration } from "@/controllers/use-moderation";
import type { ModerationAction, ModerationActionInput } from "@/models";
import {
  AppPage,
  PageHeader,
  PageState,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "../safety/StatePanel";
import { useToasts } from "../toast-context";
import {
  MODERATION_HOME,
  QueueRows,
  QueueSkeleton,
  QueueTabs,
  QueueTabsSkeleton,
  type QueueTab,
} from "./QueueList";
import { ReportDetail, ReportSkeleton } from "./ReportDetail";
import { actionPast } from "./labels";
import { INSTANCE_QUEUE_PATH } from "@/lib/cloud";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

/** Under 744 the panel keeps the phone's 48 px under the tabs. */
const PHONE_PANEL = "max-md:pt-12";

/**
 * The report pane's title, level with the list's first row; the arrow back
 * to the list only while the list is not beside it.
 */
function ReportPaneHeader() {
  const t = useT();
  const { barProps } = useHideOnScroll({ below: 744 });
  return (
    <div
      {...barProps}
      data-pane-header=""
      className={clsx(
        PHONE_TOP_BAR,
        "flex h-top-bar shrink-0 items-center justify-center md:h-auto md:min-h-10 md:justify-start md:gap-3 md:px-page",
      )}
    >
      <Link
        href={MODERATION_HOME}
        aria-label={t("Back to reports")}
        className="absolute start-3 top-2 grid size-10 cursor-pointer place-items-center rounded-pill md:size-11 text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:static md:-my-0.5 md:-ms-4.5 md:-me-0.5 min-[880px]:hidden"
      >
        <ChevronLeft size={24} aria-hidden />
      </Link>
      <h2 className="text-body-lg font-semibold text-text md:font-display md:text-title-lg min-[880px]:text-title">
        {t("Report")}
      </h2>
    </div>
  );
}

export function ModerationView() {
  const t = useT();
  const pressBuyers = useCapability("press_buyers");
  const { reports, loading, error, forbidden, reload, act } = useModeration();
  const { showToast } = useToasts();
  const router = useRouter();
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
      showToast({ kind: "error", message: N_("Action failed — try again") });
    }
  };

  const stateBlock = loading ? null : forbidden ? (
    <StatePanel
      kind="denied"
      icon={Shield}
      title={t("Moderation is for Apparule staff")}
      body={t("Sign in with a staff account to review reports.")}
      className={PHONE_PANEL}
    />
  ) : error ? (
    <StatePanel
      kind="error"
      title={t("Couldn’t load the queue")}
      body={t("Check your connection and try again.")}
      actionLabel={t("Try Again")}
      onAction={() => void reload()}
      className={PHONE_PANEL}
    />
  ) : listed.length === 0 ? (
    <StatePanel
      kind="empty"
      title={tab === "open" ? t("No open reports") : t("Nothing actioned yet")}
      body={
        tab === "open"
          ? t("New reports show up here.")
          : t("Answered reports show up here.")
      }
      className={PHONE_PANEL}
    />
  ) : null;
  // Nothing to list: the state takes the whole body, no pane beside it.
  const listless = stateBlock !== null;
  const alone = Boolean(param) && ready && !listless;

  return (
    // under 744 the phone screen's full height, as before
    <AppPage fill={!listless} className="max-md:min-h-screen">
      {/* A report's own address under 880: the report is the page. */}
      <div
        className={clsx(
          "flex shrink-0 flex-col",
          alone && "hidden min-[880px]:flex",
        )}
      >
        <PageHeader
          title={t("Moderation")}
          back={{
            label: N_("Back"),
            onBack: () => router.push("/dashboard/settings"),
          }}
        />
        <p className="hidden text-body text-text-2 md:mt-1 md:block">
          {t("Open reports first, then the audit trail.")}
        </p>
        <div className="mx-4 flex gap-4 md:mx-0 md:mt-1">
          <Link
            href="/dashboard/admin/disputes"
            className="w-fit cursor-pointer text-body font-semibold text-accent-text hover:underline"
          >
            {t("Disputes")}
          </Link>
          <Link
            href="/dashboard/admin/money"
            className="w-fit cursor-pointer text-body font-semibold text-accent-text hover:underline"
          >
            {t("Money")}
          </Link>
          <Link
            href={INSTANCE_QUEUE_PATH}
            className="w-fit cursor-pointer text-body font-semibold text-accent-text hover:underline"
          >
            {t("Instance Requests")}
          </Link>
          {pressBuyers ? (
            <Link
              href="/dashboard/admin/verifications"
              className="w-fit cursor-pointer text-body font-semibold text-accent-text hover:underline"
            >
              {t("Verifications")}
            </Link>
          ) : null}
        </div>
        {ready ? (
          <PageToolbar label={t("Report lists")}>
            <QueueTabs tab={tab} openCount={open.length} onChange={setTab} />
          </PageToolbar>
        ) : loading ? (
          // from 744 the tabs keep their place while the queue loads
          <PageToolbar className="max-md:hidden">
            <QueueTabsSkeleton />
          </PageToolbar>
        ) : null}
      </div>
      {listless ? (
        // under 744 the state sits under the tabs, as the phone screen drew it
        <PageState className="max-md:items-stretch max-md:justify-start max-md:py-0">
          {stateBlock}
        </PageState>
      ) : (
        <div
          data-testid="moderation-frame"
          className="flex min-h-0 w-full flex-1 pb-28 md:pb-0 min-[880px]:mt-6 min-[880px]:gap-8"
        >
          <section
            aria-label={t("Reports")}
            data-testid="moderation-list-pane"
            className={clsx(
              // The rows' 16 px inset bleeds past the content edge, so their
              // glyphs line up with the title and the tabs.
              "w-full shrink-0 md:-mx-4 md:mt-4 md:w-[calc(100%+2rem)] min-[880px]:mx-0 min-[880px]:-ms-4 min-[880px]:mt-0 min-[880px]:block min-[880px]:w-[320px] min-[880px]:overflow-y-auto lg:w-[360px] xl:w-[400px]",
              alone ? "hidden" : "block",
            )}
          >
            {loading ? (
              <QueueSkeleton />
            ) : (
              <QueueRows reports={listed} selectedId={shown?.id ?? null} />
            )}
          </section>
          <div
            data-testid="moderation-report-pane"
            className={clsx(
              "min-w-0 flex-1 md:-mx-4 min-[880px]:ms-0 min-[880px]:-me-4 min-[880px]:flex min-[880px]:flex-col min-[880px]:overflow-y-auto",
              alone ? "block" : "hidden",
            )}
          >
            {loading ? (
              // from 880 the open report's place, beside the loading list
              <div className="hidden min-[880px]:contents">
                <ReportPaneHeader />
                <ReportSkeleton />
              </div>
            ) : shown ? (
              <>
                <ReportPaneHeader />
                <ReportDetail key={shown.id} report={shown} onAct={onAct} />
              </>
            ) : null}
          </div>
        </div>
      )}
    </AppPage>
  );
}
