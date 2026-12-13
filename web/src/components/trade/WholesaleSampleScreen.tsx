"use client";

// One sample request (R122): the look and size asked for, and the designer's
// Approve, Decline (with a reason) and Mark Shipped (with a shipping note).
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { useSampleRequest } from "@/controllers/use-wholesale-orders";
import { formatAgoPhrase } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import type { SampleRequest } from "@/models/entities/trade";
import {
  NoteSheet,
  StatePill,
  WHOLESALE_PATH,
  useWholesaleError,
} from "./wholesale-parts";
import { ErrorState } from "@/components/ui/ErrorState";

type Sheet = "approve" | "decline" | "ship";

function Detail({
  sample,
  desk,
}: {
  sample: SampleRequest;
  desk: ReturnType<typeof useSampleRequest>;
}) {
  const t = useT();
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const designer = sample.as === "designer";
  const failure = useWholesaleError(desk.error);
  const other = designer ? sample.store_name : sample.designer.display_name;
  const sheets: Record<
    Sheet,
    {
      title: string;
      label: string;
      required: boolean;
      run: (note: string) => Promise<boolean>;
    }
  > = {
    approve: {
      title: t("Approve Sample"),
      label: t("Note to the buyer"),
      required: false,
      run: desk.approve,
    },
    decline: {
      title: t("Decline Sample"),
      label: t("Reason"),
      required: true,
      run: desk.decline,
    },
    ship: {
      title: t("Mark Shipped"),
      label: t("Shipping note or tracking"),
      required: false,
      run: desk.ship,
    },
  };
  const open = sheet ? sheets[sheet] : null;
  return (
    <div
      className="flex flex-col gap-4 px-4 pb-6 pt-2"
      data-testid="wholesale-sample"
    >
      {failure ? <Banner tone="warn">{failure}</Banner> : null}
      <div className="flex items-center gap-3">
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="truncate font-display text-body-lg font-bold text-text">
            {other}
          </span>
          <span className="text-caption text-text-2">
            {formatAgoPhrase(sample.created_at)}
          </span>
        </div>
        <StatePill state={sample.state} />
      </div>
      <p className="text-body text-text">
        {sample.caption} · {sample.size_label}
      </p>
      {sample.note ? (
        <p className="whitespace-pre-line break-words text-body text-text">
          {t("Note: {note}", { note: sample.note })}
        </p>
      ) : null}
      {sample.decision_note ? (
        <p
          data-testid="sample-decision-note"
          className="whitespace-pre-line break-words text-body text-text"
        >
          {t("Reply: {note}", { note: sample.decision_note })}
        </p>
      ) : null}
      {designer && sample.state === "requested" ? (
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => setSheet("approve")}>{t("Approve")}</Button>
          <Button kind="secondary" onClick={() => setSheet("decline")}>
            {t("Decline")}
          </Button>
        </div>
      ) : null}
      {designer && sample.state === "approved" ? (
        <div>
          <Button onClick={() => setSheet("ship")}>{t("Mark Shipped")}</Button>
        </div>
      ) : null}
      <NoteSheet
        key={sheet ?? "closed"}
        open={open !== null}
        title={open?.title ?? ""}
        label={open?.label ?? ""}
        confirmLabel={open?.title ?? ""}
        required={open?.required ?? false}
        busy={desk.busy}
        onClose={() => setSheet(null)}
        onConfirm={open?.run ?? (async () => false)}
      />
    </div>
  );
}

export function WholesaleSampleScreen({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const desk = useSampleRequest(id);
  return (
    <section
      aria-label={t("Sample Request")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="wholesale-sample-screen"
    >
      <PageHeader
        title={t("Sample Request")}
        back={{ onBack: () => router.push(WHOLESALE_PATH) }}
      />
      {desk.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : desk.state.status === "denied" ? (
        <p className="px-4 pt-2 text-body text-text-2">
          {t("This sample request isn’t available.")}
        </p>
      ) : desk.state.status === "error" ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={desk.reload}
        />
      ) : (
        <Detail sample={desk.state.data} desk={desk} />
      )}
    </section>
  );
}
