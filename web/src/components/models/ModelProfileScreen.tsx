"use client";

// A model's portfolio profile (R24): the header with walks, shoots and tagged
// counts, height, sizes and city, the Book button for designers and organisers
// aged 18 and over, and the portfolio and tagged-looks grids as 3:4 tiles at
// every width.
import { useRouter } from "next/navigation";
import { useState } from "react";
import { Camera, Shirt } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { PostDialog } from "@/components/dashboard/post/PostDialog";
import { useToasts } from "@/components/dashboard/toast-context";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { GridTile } from "@/components/ui/GridTile";
import { PagedFooter } from "@/components/ui/PagedFooter";
import {
  ProfileHeader,
  ProfileHeaderSkeleton,
} from "@/components/ui/ProfileHeader";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { Tabs } from "@/components/ui/Tabs";
import { useModelProfile, useTaggedLooks } from "@/controllers/use-models";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import { postTile } from "@/controllers/use-public-profile";
import type { ModelProfile, ModelSizes } from "@/models/entities/modelling";
import { BookingDialog } from "./BookingDialog";
import { PortfolioViewer } from "./PortfolioViewer";
import {
  MODEL_GRID,
  PortfolioGridSkeleton,
  PortfolioTile,
} from "./model-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const SIZE_ROWS: { key: keyof ModelSizes; label: string; unit?: string }[] = [
  { key: "bust_cm", label: N_("Bust"), unit: "cm" },
  { key: "waist_cm", label: N_("Waist"), unit: "cm" },
  { key: "hip_cm", label: N_("Hip"), unit: "cm" },
  { key: "shoe_eu", label: N_("Shoe (EU)") },
  { key: "dress", label: N_("Dress") },
];

/** The size rows a model filled in. */
export function sizeRows(
  sizes: ModelSizes,
): { label: string; value: string }[] {
  return SIZE_ROWS.flatMap(({ key, label, unit }) => {
    const value = sizes[key];
    return value === null || value === undefined || value === ""
      ? []
      : [{ label, value: unit ? `${value} ${unit}` : String(value) }];
  });
}

function Details({ profile }: { profile: ModelProfile }) {
  const rows = [
    ...(profile.height_cm
      ? [{ label: N_("Height"), value: `${profile.height_cm} cm` }]
      : []),
    ...sizeRows(profile.sizes),
  ];
  return (
    <div
      data-testid="model-details"
      className="flex flex-col gap-4 px-page pb-4 md:px-0"
    >
      {profile.bio ? (
        <p className="max-w-[560px] text-body text-text">{profile.bio}</p>
      ) : null}
      {rows.length > 0 ? (
        <dl className="grid grid-cols-3 gap-4 sm:grid-cols-5 md:max-w-[560px]">
          {rows.map((row) => (
            <div key={row.label} className="flex flex-col">
              <dt className="text-micro text-text-2">{row.label}</dt>
              <dd className="tnum text-body font-semibold text-text">
                {row.value}
              </dd>
            </div>
          ))}
        </dl>
      ) : null}
      {profile.rate_note ? (
        <p className="text-caption text-text-2">{profile.rate_note}</p>
      ) : null}
    </div>
  );
}

/** The profile's loading drawing: header, details lines, tabs and the tile grid. */
export function ModelProfileSkeleton() {
  return (
    <div data-testid="model-profile-skeleton" aria-hidden>
      <ProfileHeaderSkeleton />
      <div className="flex flex-col gap-3 px-page pb-4 md:px-0">
        <SkeletonBlock className="h-3.5 w-80 max-w-full rounded-pill" />
        <SkeletonBlock className="h-10 w-full max-w-[560px] rounded-card" />
      </div>
      <SkeletonBlock className="mb-3 h-12 w-full rounded-none" />
      <PortfolioGridSkeleton />
    </div>
  );
}

export function ModelProfileScreen({ username }: { username: string }) {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const { state, reload } = useModelProfile(username);
  const [tab, setTab] = useState<"first" | "second">("first");
  const tagged = useTaggedLooks(tab === "second" ? username : null);
  const [booking, setBooking] = useState(false);
  const [openPost, setOpenPost] = useState<string | null>(null);
  const [viewing, setViewing] = useState<number | null>(null);
  const currency = useViewerCurrency();
  const own = account?.username === username;
  const back = {
    label: N_("Back to Models"),
    onBack: () => router.push("/dashboard/models"),
  };

  if (state.status === "loading") {
    return (
      <AppPage>
        <PageHeader title={t("Model")} back={back} />
        <PageBody>
          <ModelProfileSkeleton />
        </PageBody>
      </AppPage>
    );
  }
  if (state.status !== "ready" || !state.data) {
    const missing = state.status === "denied";
    return (
      <AppPage>
        <PageHeader title={t("Model")} back={back} />
        <PageState>
          <div data-testid="model-profile" data-state="error">
            {missing ? (
              <EmptyState
                context="profile"
                icon={Camera}
                title={t("This model isn't available")}
                line={t("The profile may have moved or been turned off.")}
              />
            ) : (
              <ErrorState
                title={t("Couldn't load this model")}
                onRetry={reload}
                master
              />
            )}
          </div>
        </PageState>
      </AppPage>
    );
  }

  const profile = state.data;
  const person = profile.person;
  const meta = [profile.city, profile.headline].filter(Boolean).join(" · ");
  const action = own
    ? {
        label: N_("Edit Portfolio"),
        onClick: () => router.push("/dashboard/models/edit"),
      }
    : profile.my_booking_open
      ? {
          label: N_("Book"),
          tone: "accent" as const,
          onClick: () => setBooking(true),
        }
      : !profile.bookable
        ? {
            label: N_("Not Taking Bookings"),
            onClick: () => {},
            disabled: true,
          }
        : undefined;

  return (
    <AppPage>
      <PageHeader title={person.display_name} back={back} />
      <PageBody>
        <div data-testid="model-profile" data-state="ready">
          <ProfileHeader
            name={person.display_name}
            avatarSrc={person.avatar_url}
            ring="seen"
            stats={[
              { label: N_("Walks"), figure: profile.walks_count },
              { label: N_("Shoots"), figure: profile.shoots_count },
              { label: N_("Tagged"), figure: profile.tagged_posts_count },
            ]}
            bio={profile.headline || undefined}
            meta={meta || undefined}
            metaIcon="pin"
            primary={action}
          />
          <Details profile={profile} />
          <Tabs
            kind="text"
            labels={["Portfolio", "Tagged Looks"]}
            active={tab}
            onChange={setTab}
            className="mb-3"
          />
          {tab === "first" ? (
            profile.portfolio.length === 0 ? (
              <EmptyState
                context="profile"
                icon={Camera}
                title={t("No portfolio yet")}
                line={t("Walks and shoots show up here.")}
              />
            ) : (
              <ul className={MODEL_GRID} aria-label={t("Portfolio")}>
                {profile.portfolio.map((item, index) => (
                  <li key={item.id}>
                    <PortfolioTile
                      item={item}
                      onOpen={() => setViewing(index)}
                    />
                  </li>
                ))}
              </ul>
            )
          ) : tagged.state.status === "loading" ? (
            <PortfolioGridSkeleton />
          ) : tagged.state.status === "ready" ? (
            tagged.state.data.length === 0 ? (
              <EmptyState
                context="profile"
                icon={Shirt}
                title={t("No tagged looks yet")}
                line={t("Looks a designer tags them in show up here.")}
              />
            ) : (
              <>
                <ul className={MODEL_GRID} aria-label={t("Tagged looks")}>
                  {tagged.state.data.map((post) => {
                    const tile = postTile(post);
                    return (
                      <li key={post.id}>
                        <GridTile
                          src={tile.src ?? undefined}
                          alt={tile.alt}
                          likeCount={tile.likeCount}
                          commentCount={tile.commentCount}
                          carousel={tile.carousel}
                          onClick={() => setOpenPost(post.id)}
                        />
                      </li>
                    );
                  })}
                </ul>
                <PagedFooter
                  hasMore={tagged.more.hasMore}
                  loading={tagged.more.loadingMore}
                  failed={tagged.more.loadMoreFailed}
                  onLoadMore={tagged.more.loadMore}
                  count={tagged.state.data.length}
                  skeleton={<PortfolioGridSkeleton count={5} />}
                  testId="tagged-footer"
                />
              </>
            )
          ) : (
            <ErrorState
              title={t("Couldn't load tagged looks")}
              onRetry={tagged.reload}
              master
            />
          )}
        </div>
      </PageBody>
      <BookingDialog
        open={booking}
        onOpenChange={setBooking}
        username={username}
        displayName={person.display_name}
        currency={currency}
        onBooked={() => {
          showToast({ kind: "success", message: N_("Booking request sent") });
          router.push("/dashboard/bookings");
        }}
      />
      <PortfolioViewer
        items={profile.portfolio}
        index={viewing}
        onIndexChange={setViewing}
        onClose={() => setViewing(null)}
      />
      <PostDialog
        postId={openPost}
        onOpenChange={(open) => !open && setOpenPost(null)}
      />
    </AppPage>
  );
}
