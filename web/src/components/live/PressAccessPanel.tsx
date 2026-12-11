"use client";

// A ticketed show's gate for a press account (R122): staff must have verified
// the account, then it asks the host for access to the event; once approved
// the stream opens again. Other viewers see nothing here.
import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useCapability } from "@/controllers/use-capabilities";
import { useRoles } from "@/controllers/use-roles";
import { usePressAccess } from "@/controllers/use-trade";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { TextLine } from "@/components/dashboard/settings/TradeParts";
import { useT } from "@/i18n/I18nProvider";

const PILL =
  "inline-flex h-8 items-center whitespace-nowrap rounded-pill border border-border bg-bg-elev px-3 text-micro font-semibold text-text";

function RequestSheet({
  open,
  busy,
  failed,
  onClose,
  onSend,
}: {
  open: boolean;
  busy: boolean;
  failed: boolean;
  onClose: () => void;
  onSend: (note: string) => Promise<boolean>;
}) {
  const t = useT();
  const [note, setNote] = useState("");
  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) onClose();
      }}
      title={t("Request Press Access")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (busy) return;
          void onSend(note.trim()).then((sent) => {
            if (sent) onClose();
          });
        }}
      >
        <p className="text-body text-text-2">
          {t("Tell the host which outlet you cover this show for.")}
        </p>
        {failed ? <Banner tone="warn">{t("pressRequestFailed")}</Banner> : null}
        <TextLine
          label={t("pressRequestNote")}
          value={note}
          onChange={setNote}
          maxLength={500}
          multiline
        />
        <footer className="flex gap-2">
          <Button kind="secondary" className="flex-1" onClick={onClose}>
            {t("Cancel")}
          </Button>
          <Button type="submit" className="flex-1" loading={busy}>
            {t("pressRequestSend")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

function Body({
  liveId,
  onApproved,
}: {
  liveId: string;
  onApproved: () => void;
}) {
  const t = useT();
  const access = usePressAccess(liveId);
  const [asking, setAsking] = useState(false);
  const opened = useRef(false);
  const data = access.state.status === "ready" ? access.state.data : null;
  const approved = data?.state === "approved";
  useEffect(() => {
    // Approved while the page was open: the stream admits the account now.
    if (approved && !opened.current) {
      opened.current = true;
      onApproved();
    }
  }, [approved, onApproved]);
  if (access.state.status === "loading" || !data) return null;
  return (
    <div
      data-testid="press-access"
      className="mx-auto mt-4 flex w-full max-w-[320px] flex-col items-center gap-3 px-4 text-center"
    >
      {!data.verified ? (
        <>
          <p className="text-body text-text-2">
            {t(
              "Staff must verify your press account before you can ask for access.",
            )}
          </p>
          <Link
            href="/dashboard/settings/press"
            className="cursor-pointer text-body font-semibold text-accent-text hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
          >
            {t("Open Press Account")}
          </Link>
        </>
      ) : data.state === "approved" ? (
        <>
          <span className={PILL}>{t("Press Access Approved")}</span>
          <Button onClick={onApproved}>{t("Join the Stream")}</Button>
        </>
      ) : data.state === "requested" ? (
        <span className={PILL} data-testid="press-access-requested">
          {t("Press Access Requested")}
        </span>
      ) : (
        <>
          {data.state === "declined" ? (
            <p
              className="text-body text-text-2"
              data-testid="press-access-declined"
            >
              {data.decision_note
                ? t("The host declined your press request: {note}", {
                    note: data.decision_note,
                  })
                : t("The host declined your press request.")}
            </p>
          ) : null}
          {data.can_request ? (
            <Button onClick={() => setAsking(true)}>
              {t("Request Press Access")}
            </Button>
          ) : null}
        </>
      )}
      <RequestSheet
        key={asking ? "open" : "closed"}
        open={asking}
        busy={access.busy}
        failed={access.failure !== null}
        onClose={() => setAsking(false)}
        onSend={(note) => access.request(data.event_id, note)}
      />
    </div>
  );
}

/** Draws only for an account that holds the press role, where the server runs press accounts. */
export function PressAccessPanel({
  liveId,
  onApproved,
}: {
  liveId: string;
  onApproved: () => void;
}) {
  const enabled = useCapability("press_buyers");
  const roles = useRoles();
  if (!enabled || !roles.isPress) return null;
  return <Body liveId={liveId} onApproved={onApproved} />;
}
