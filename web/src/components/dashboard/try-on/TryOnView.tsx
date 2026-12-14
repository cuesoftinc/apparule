"use client";

// Try On (R4, R10, R11, R14, R59): a picture of the shopper wearing the exact
// look first (Photo), and their own 3D body wearing the garment one tap away
// (3D) to turn, zoom and judge the fit; fabric and colour switch (the picture
// is made again, the 3D body retints live); Order This carries the choice into
// the request flow. Picture or stage left, controls right from 1024; stacked
// below. Where this deployment makes no pictures the screen is the 3D stage
// alone. States: loading, fitting, no measurements, garment queued or being
// made (read again for a while, then Check Again), unavailable, failed.
import { useState, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/Button";
import { Tabs } from "@/components/ui/Tabs";
import { RequestStepperSheet } from "@/components/dashboard/feed/RequestStepperSheet";
import {
  AppPage,
  PageBody,
  PageHeader,
} from "@/components/dashboard/page-scaffold";
import { useTryOn } from "@/controllers/use-try-on";
import { useTryOnPhoto } from "@/controllers/use-try-on-photo";
import { useBodySkin } from "@/controllers/use-body-skin";
import type { TryOnState } from "@/controllers/try-on-state";
import { formatMoney } from "@/lib/format";
import { ColourPicker, FabricPicker } from "./TryOnPickers";
import { TryOnBodyStage } from "./TryOnBodyStage";
import { TryOnLayout } from "./TryOnLayout";
import {
  TryOnNotice,
  TryOnNoticeCard,
  type TryOnNoticeAction,
} from "./TryOnNotice";
import { lookName } from "./look-name";
import { TryOnPhoto } from "./TryOnPhoto";
import { TryOnSkeleton, TryOnStageSkeleton } from "./TryOnSkeleton";
import { tNow, N_ } from "@/i18n/marker";

interface Notice {
  title: string;
  body: string;
  action?: TryOnNoticeAction;
  postHref?: string;
}

/** The message of every state that is not the stage, or null where the stage shows. */
function noticeFor(state: TryOnState, retry: () => void): Notice | null {
  switch (state.kind) {
    case "no_measurements":
      return {
        title: N_("Add Your Measurements"),
        body: N_(
          "Try On builds your 3D body from your measurements. Add them once and every look fits you.",
        ),
        action: {
          label: N_("Take Measurements"),
          href: "/dashboard/vault?capture=1",
        },
      };
    case "garment_pending":
      return state.queued
        ? {
            title: N_("3D Dress Queued"),
            body: N_(
              "The designer's look is waiting its turn to be made in 3D. Try On turns on by itself when it is ready.",
            ),
          }
        : {
            title: N_("Making the 3D Dress"),
            body: N_(
              "The designer's look is being turned into 3D. Try On turns on by itself when it is ready.",
            ),
          };
    case "garment_late":
      return {
        title: N_("Still Making the 3D Dress"),
        body: N_(
          "This is taking longer than usual. Check again in a few minutes, or request the look made to your measurements.",
        ),
        action: { label: N_("Check Again"), onClick: retry },
      };
    case "unavailable":
      return {
        title: N_("Try On Isn't Ready"),
        body:
          state.reason === "failed"
            ? tNow(
                "The 3D dress could not be made from this look. You can still request it made to your measurements.",
              )
            : tNow(
                "This look has no 3D dress yet. You can still request it made to your measurements.",
              ),
      };
    case "fit_failed":
      return {
        title: N_("Fitting Took Too Long"),
        body: N_("We couldn't fit this look to your body just now."),
        action: { label: N_("Try Again"), onClick: retry },
      };
    case "not_found":
      return {
        title: N_("This Look Isn't Available"),
        body: N_("It may have been removed."),
        postHref: "/dashboard",
      };
    case "error":
      return {
        title: N_("Couldn't Open Try On"),
        body: state.offline
          ? tNow("You look offline. Check your connection and try again.")
          : tNow("Something went wrong. Try again."),
        action: { label: N_("Try Again"), onClick: retry },
      };
    default:
      return null;
  }
}

/** The states in which the Photo and 3D tabs are offered. */
const TABBED: TryOnState["kind"][] = [
  "fitting",
  "ready",
  "no_measurements",
  "fit_failed",
];

export function TryOnView({ postId }: { postId: string }) {
  const router = useRouter();
  const t = useTryOn(postId);
  const [ordering, setOrdering] = useState(false);
  const [tab, setTab] = useState<"first" | "second">("first");
  const wearer = useBodySkin();
  const photo = useTryOnPhoto(postId, t.look, t.savedChoice, tab === "first");
  const postHref = `/p/${postId}`;
  const { state } = t;
  const tabbed =
    photo.state.kind !== "off" && TABBED.includes(state.kind) && !!t.look;

  const controls = (() => {
    const { look, post, fabric, colour } = t;
    if (!look || !post || !fabric || !colour) return null;
    const price =
      look.price ??
      (post.base_price_cents !== null
        ? { amount_minor: post.base_price_cents, currency: post.currency }
        : null);
    return (
      <>
        <div data-slot="title" className="flex flex-col gap-1">
          <h2 className="font-display text-title font-bold text-text">
            {lookName(look.title || post.caption)}
          </h2>
          <p className="text-body text-text-2">
            {[
              look.designer.display_name || post.designer.display_name,
              look.city,
            ]
              .filter(Boolean)
              .join(" · ")}
          </p>
          <p className="tnum text-body-lg font-bold text-text">
            {price
              ? formatMoney(price.amount_minor, price.currency)
              : tNow("Quote on request")}
          </p>
        </div>
        <FabricPicker
          options={t.fabrics}
          value={fabric.id}
          onChange={t.pickFabric}
        />
        <ColourPicker
          options={t.colours}
          value={colour.id}
          onChange={t.pickColour}
        />
        <div data-slot="order">
          <Button
            data-testid="order-this"
            className="w-full"
            onClick={() => setOrdering(true)}
          >
            {tNow("Order This")}
          </Button>
        </div>
      </>
    );
  })();

  const stage3d = (): ReactNode => {
    if (state.kind === "ready" && t.look) {
      if (!wearer.ready) {
        return <TryOnStageSkeleton message={tNow("Fitting to your body")} />;
      }
      return (
        <TryOnBodyStage
          glbUrl={state.glbUrl}
          garment={t.garmentLook}
          skin={wearer.skin}
          fallbackSrc={t.look.garment_3d?.preview_url ?? t.post?.media[0]?.url}
        />
      );
    }
    if (state.kind === "fitting") {
      return <TryOnStageSkeleton message={tNow("Fitting to your body")} />;
    }
    const notice = noticeFor(state, t.retry);
    return notice ? (
      <TryOnNoticeCard
        title={notice.title}
        body={notice.body}
        action={notice.action}
      />
    ) : null;
  };

  let body: ReactNode;
  if (state.kind === "loading") {
    body = <TryOnSkeleton />;
  } else if (tabbed && controls && t.post) {
    body = (
      <>
        <TryOnLayout
          stage={
            <div className="flex flex-col gap-4">
              <div data-slot="tabs">
                <Tabs labels={["Photo", "3D"]} active={tab} onChange={setTab} />
              </div>
              <div
                data-slot="panel"
                role="tabpanel"
                aria-label={tab === "first" ? tNow("Photo") : "3D"}
              >
                {tab === "first" ? (
                  <TryOnPhoto
                    state={photo.state}
                    onRetry={photo.retry}
                    onAllow={photo.allow}
                    onNotNow={photo.decline}
                    onDelete={photo.remove}
                  />
                ) : (
                  stage3d()
                )}
              </div>
            </div>
          }
          controls={controls}
        />
        <RequestStepperSheet
          post={ordering ? t.post : null}
          choice={t.orderChoice}
          onOpenChange={setOrdering}
        />
      </>
    );
  } else if (state.kind === "fitting") {
    body = (
      <TryOnSkeleton message={tNow("Fitting to your body")} tabs={false} />
    );
  } else if (state.kind === "ready" && controls && t.post) {
    body = (
      <>
        <TryOnLayout stage={stage3d()} controls={controls} />
        <RequestStepperSheet
          post={ordering ? t.post : null}
          choice={t.orderChoice}
          onOpenChange={setOrdering}
        />
      </>
    );
  } else {
    const notice = noticeFor(state, t.retry);
    body = notice ? (
      <TryOnNotice
        postHref={notice.postHref ?? postHref}
        title={notice.title}
        body={notice.body}
        action={notice.action}
      />
    ) : null;
  }

  return (
    <AppPage>
      <PageHeader
        title={tNow("Try On")}
        back={{ label: N_("Back"), onBack: () => router.back() }}
      />
      <PageBody>{body}</PageBody>
    </AppPage>
  );
}
