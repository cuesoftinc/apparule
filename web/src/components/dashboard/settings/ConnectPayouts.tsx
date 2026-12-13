"use client";

// Stripe Connect payouts (R39): where Paystack does not pay, the designer
// finishes Stripe's hosted onboarding and comes back to this pane, which
// shows what Stripe last said (pending, needs info, active).
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { CircleAlert, Check } from "@/components/icons";
import { ApiError } from "@/lib/api";
import type { ConnectStatus } from "@/models";
import { designerRepo } from "@/models/repositories/designer-repo";
import { Button } from "@/components/ui/Button";
import { PaneFormSkeleton, PANE_FORM } from "./PaneParts";
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

type State =
  | { phase: "loading" }
  | { phase: "failed" }
  | { phase: "ready"; connect: ConnectStatus };

const COPY: Record<
  ConnectStatus["state"],
  { line: string; action: string | null }
> = {
  none: {
    line: N_(
      "Payouts in your country go through Stripe. You finish a short form on Stripe, then come back here.",
    ),
    action: N_("Set Up Payouts"),
  },
  pending: {
    line: N_(
      "Stripe hasn't finished setting up your payouts. Finish the form, or check back once Stripe has reviewed it.",
    ),
    action: N_("Continue Setup"),
  },
  needs_info: {
    line: N_("Stripe needs more information before it can pay you."),
    action: N_("Update Details"),
  },
  active: {
    line: N_("Payouts are on. Settled earnings go to your Stripe account."),
    action: null,
  },
};

export function ConnectPayouts({ country }: { country: string }) {
  const t = useT();
  const router = useRouter();
  const [state, setState] = useState<State>({ phase: "loading" });
  const [starting, setStarting] = useState(false);
  const [openingDashboard, setOpeningDashboard] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const refreshed = useRef(false);

  const load = useCallback(
    () =>
      designerRepo.payoutAccount().then(
        (a) =>
          setState({
            phase: "ready",
            connect: a.connect ?? { state: "none", due: [] },
          }),
        () => setState({ phase: "failed" }),
      ),
    [],
  );

  const start = useCallback(async () => {
    setStarting(true);
    setError(null);
    try {
      const link = await designerRepo.connectOnboarding();
      window.location.assign(link.url);
    } catch (e) {
      setError(
        e instanceof ApiError ? e.message : "Couldn't open Stripe. Try again.",
      );
      setStarting(false);
    }
  }, []);

  const openDashboard = useCallback(async () => {
    setOpeningDashboard(true);
    setError(null);
    try {
      const link = await designerRepo.connectDashboard();
      window.location.assign(link.url);
    } catch (e) {
      setError(
        e instanceof ApiError ? e.message : "Couldn't open Stripe. Try again.",
      );
      setOpeningDashboard(false);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  // Stripe sends an expired or reused link back with connect=refresh.
  useEffect(() => {
    if (
      state.phase === "ready" &&
      !refreshed.current &&
      new URLSearchParams(window.location.search).get("connect") === "refresh"
    ) {
      refreshed.current = true;
      void start();
    }
  }, [state, start]);

  if (state.phase === "loading") {
    return <PaneFormSkeleton intro={2} fields={0} />;
  }
  if (state.phase === "failed") {
    return (
      <ErrorState
        fill
        title={t("Your payout status couldn’t be loaded")}
        onRetry={() => {
          setState({ phase: "loading" });
          void load();
        }}
      />
    );
  }
  const { connect } = state;
  const copy = COPY[connect.state];
  return (
    <div
      data-testid="connect-payouts"
      className={clsx(
        "flex flex-1 flex-col gap-3 px-page pb-8 pt-2 md:pt-6",
        PANE_FORM,
      )}
    >
      <p className="text-body-lg text-text-2">{copy.line}</p>
      <div
        role="status"
        data-testid="connect-status"
        className="flex items-center gap-3 border-b border-border py-3 text-body-lg text-text"
      >
        {connect.state === "active" ? (
          <Check size={20} aria-hidden className="text-success" />
        ) : (
          <CircleAlert size={20} aria-hidden className="text-text-2" />
        )}
        {
          {
            none: N_("Not set up"),
            pending: N_("Pending"),
            needs_info: N_("Needs more information"),
            active: N_("Active"),
          }[connect.state]
        }
        {country ? ` · ${country}` : null}
      </div>
      {error ? (
        <p role="alert" className="text-caption text-error">
          {error}
        </p>
      ) : null}
      <ButtonGroup fill>
        {copy.action ? (
          <Button
            kind="primary"
            loading={starting}
            onClick={() => void start()}
          >
            {copy.action}
          </Button>
        ) : (
          <Button
            kind="primary"
            onClick={() => router.push("/dashboard/earnings")}
          >
            {t("Done")}
          </Button>
        )}
        {connect.state !== "none" ? (
          <Button
            kind="secondary"
            loading={openingDashboard}
            onClick={() => void openDashboard()}
          >
            {t("Open Stripe Dashboard")}
          </Button>
        ) : null}
      </ButtonGroup>
    </div>
  );
}
