"use client";

// Try On (R4, R10, R11, R14): the shopper's own 3D body wearing the post's
// garment, turned and zoomed in the viewer; fabric and colour switch live;
// Order This carries the choice into the request flow. Stage left, controls
// right from 1024; stacked below. States: loading and fitting (the layout's
// skeleton), no measurements, garment still being made, unavailable, failed.
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/Button";
import { RequestStepperSheet } from "@/components/dashboard/feed/RequestStepperSheet";
import {
  AppPage,
  PageBody,
  PageHeader,
} from "@/components/dashboard/page-scaffold";
import { useTryOn } from "@/controllers/use-try-on";
import { formatMoney } from "@/lib/format";
import { ColourPicker, FabricPicker } from "./TryOnPickers";
import { TryOnBodyStage } from "./TryOnBodyStage";
import { TryOnLayout } from "./TryOnLayout";
import { TryOnNotice } from "./TryOnNotice";
import { TryOnSkeleton } from "./TryOnSkeleton";

export function TryOnView({ postId }: { postId: string }) {
  const router = useRouter();
  const t = useTryOn(postId);
  const [ordering, setOrdering] = useState(false);
  const postHref = `/p/${postId}`;
  const { state } = t;

  let body;
  if (state.kind === "loading") {
    body = <TryOnSkeleton />;
  } else if (state.kind === "fitting") {
    body = <TryOnSkeleton message="Fitting to your body" />;
  } else if (
    state.kind === "ready" &&
    t.look &&
    t.post &&
    t.fabric &&
    t.colour
  ) {
    const { look, post } = t;
    const price =
      look.price ??
      (post.base_price_cents !== null
        ? { amount_minor: post.base_price_cents, currency: post.currency }
        : null);
    body = (
      <>
        <TryOnLayout
          stage={
            <TryOnBodyStage
              glbUrl={state.glbUrl}
              garment={t.garmentLook}
              fallbackSrc={look.garment_3d?.preview_url ?? post.media[0]?.url}
            />
          }
          controls={
            <>
              <div data-slot="title" className="flex flex-col gap-1">
                <h2 className="font-display text-title font-bold text-text">
                  {look.title || post.caption}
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
                    : "Quote on request"}
                </p>
              </div>
              <FabricPicker
                options={t.fabrics}
                value={t.fabric.id}
                onChange={t.pickFabric}
              />
              <ColourPicker
                options={t.colours}
                value={t.colour.id}
                onChange={t.pickColour}
              />
              <div data-slot="order">
                <Button
                  data-testid="order-this"
                  className="w-full"
                  onClick={() => setOrdering(true)}
                >
                  Order This
                </Button>
              </div>
            </>
          }
        />
        <RequestStepperSheet
          post={ordering ? post : null}
          choice={t.orderChoice}
          onOpenChange={setOrdering}
        />
      </>
    );
  } else if (state.kind === "no_measurements") {
    body = (
      <TryOnNotice
        postHref={postHref}
        title="Add Your Measurements"
        body="Try On builds your 3D body from your measurements. Add them once and every look fits you."
        action={{
          label: "Take Measurements",
          href: "/dashboard/vault?capture=1",
        }}
      />
    );
  } else if (state.kind === "garment_pending") {
    body = (
      <TryOnNotice
        postHref={postHref}
        title="Making the 3D Dress"
        body="The designer's look is being turned into 3D. Try On turns on by itself when it is ready."
      />
    );
  } else if (state.kind === "unavailable") {
    body = (
      <TryOnNotice
        postHref={postHref}
        title="Try On Isn't Ready"
        body={
          state.reason === "failed"
            ? "The 3D dress could not be made from this look. You can still request it made to your measurements."
            : "This look has no 3D dress yet. You can still request it made to your measurements."
        }
      />
    );
  } else if (state.kind === "fit_failed") {
    body = (
      <TryOnNotice
        postHref={postHref}
        title="Fitting Took Too Long"
        body="We couldn't fit this look to your body just now."
        action={{ label: "Try Again", onClick: t.retry }}
      />
    );
  } else if (state.kind === "not_found") {
    body = (
      <TryOnNotice
        postHref="/dashboard"
        title="This Look Isn't Available"
        body="It may have been removed."
      />
    );
  } else {
    body = (
      <TryOnNotice
        postHref={postHref}
        title="Couldn't Open Try On"
        body={
          state.kind === "error" && state.offline
            ? "You look offline. Check your connection and try again."
            : "Something went wrong. Try again."
        }
        action={{ label: "Try Again", onClick: t.retry }}
      />
    );
  }

  return (
    <AppPage>
      <PageHeader
        title="Try On"
        back={{ label: "Back", onBack: () => router.back() }}
      />
      <PageBody>{body}</PageBody>
    </AppPage>
  );
}
