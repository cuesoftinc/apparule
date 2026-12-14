"use client";

// Go Live · Setup (LV3, pages.md D-4): the camera preview, a title, the look
// pinned over the stream, comments on or off and Go Live. Designers aged 18
// and over only; the preview is the browser's camera, else the host's still.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  CircleAlert,
  MessageSquare,
  Radio,
  RefreshCw,
} from "@/components/icons";
import Image from "next/image";
import { Picture } from "@/components/ui/Picture";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { DialogField, TextField } from "@/components/ui/FormFields";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { Switch } from "@/components/ui/Switch";
import { useAuth } from "@/auth/AuthContext";
import { useCameraPreview } from "@/controllers/use-camera";
import { hostingAccess } from "@/controllers/use-events";
import { useGoLive, useLineupLooks, useOwnLooks } from "@/controllers/use-live";
import { formatMoney } from "@/lib/format";
import type { Post } from "@/models/entities/post";
import {
  CREATOR_PICTURE_FORM_GRID,
  CREATOR_TOGGLE_ROW,
  CreatorPage,
  SkeletonField,
  SkeletonToggle,
} from "@/components/create/CreatorPage";
import { PageBody, PageState } from "@/components/dashboard/page-scaffold";
import {
  AccessDialog,
  FREE,
  accessLabel,
  type AccessChoice,
} from "./LiveAccess";
import { CameraNotice } from "./CameraNotice";
import { CameraVideo } from "./LiveRoom";
import { RunningOrderSheet, entryOfPost } from "./RunningOrderSheet";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";
import { iconButtonClass } from "@/components/ui/IconButton";
import { landingAsset } from "@/lib/landing-asset";

const STILL = landingAsset("/landing/look-ankara-suit.w960.webp");

const lookTitle = (post: Post) =>
  post.caption.split("\n")[0].slice(0, 48) || tNow("Untitled look");

const lookLabel = (post: Post) =>
  post.base_price_cents === null
    ? lookTitle(post)
    : `${lookTitle(post)} · ${formatMoney(post.base_price_cents, post.currency)}`;

function Preview({ camera }: { camera: ReturnType<typeof useCameraPreview> }) {
  const t = useT();
  return (
    <div
      data-testid="live-preview"
      data-form-row="picture"
      data-camera={camera.status}
      className={clsx(
        TILE_ASPECT,
        "relative mt-2 w-full overflow-hidden rounded-2xl bg-raised md:mt-0",
      )}
    >
      <Image
        src={STILL}
        alt=""
        fill
        sizes="(max-width: 899px) 100vw, 380px"
        className="object-cover"
      />
      <CameraVideo
        stream={camera.media}
        className={clsx(
          "absolute inset-0 size-full object-cover",
          camera.status !== "on" && "hidden",
          camera.facing === "user" && "-scale-x-100",
        )}
      />
      <CameraNotice
        status={camera.status}
        onRequest={camera.request}
        className="absolute inset-x-2 top-2 z-10 flex flex-col items-center gap-2 rounded-xl bg-immersive-card/95 p-3 text-center"
      />
      <Pressable
        type="button"
        aria-label={t("Flip camera")}
        onClick={camera.flip}
        className={iconButtonClass("sm", "scrim", "absolute bottom-3 end-3")}
      >
        <RefreshCw size={18} aria-hidden />
      </Pressable>
    </div>
  );
}

function LookDialog({
  open,
  onOpenChange,
  looks,
  value,
  onSelect,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  looks: Post[];
  value: string | null;
  onSelect: (id: string | null) => void;
}) {
  const t = useT();
  const rows: { id: string | null; post?: Post }[] = [
    { id: null },
    ...looks.map((post) => ({ id: post.id, post })),
  ];
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Pinned Look")}
      centered
    >
      <ul
        role="radiogroup"
        aria-label={t("Pinned look")}
        className="flex flex-col"
      >
        {rows.map((row) => (
          <li key={row.id ?? "none"}>
            <Pressable
              type="button"
              role="radio"
              aria-checked={row.id === value}
              onClick={() => {
                onSelect(row.id);
                onOpenChange(false);
              }}
              className="flex w-full cursor-pointer items-center gap-3 rounded-card px-2 py-2.5 text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
            >
              <span
                aria-hidden
                className={clsx(
                  "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                  row.id === value ? "border-accent" : "border-line-strong",
                )}
              >
                {row.id === value ? (
                  <span className="size-2.5 rounded-pill bg-accent" />
                ) : null}
              </span>
              {row.post?.media[0] ? (
                <span className="relative size-10 shrink-0 overflow-hidden rounded-card bg-raised">
                  <Picture
                    src={row.post.media[0].url}
                    variants={row.post.media[0].variants}
                    alt=""
                    fill
                    sizes="40px"
                    className="object-cover"
                  />
                </span>
              ) : null}
              <span className="min-w-0 truncate text-body font-semibold text-text">
                {row.post ? lookLabel(row.post) : t("None")}
              </span>
            </Pressable>
          </li>
        ))}
      </ul>
    </Sheet>
  );
}

const HELPER = N_(
  "Streams last up to 4 hours and end after 5 minutes with no signal.",
);

/** Starting: the form's own rows as skeletons, row for row (LV3). */
function GoLiveFormSkeleton() {
  const t = useT();
  return (
    <div
      data-testid="go-live-skeleton"
      aria-busy="true"
      className={CREATOR_PICTURE_FORM_GRID}
    >
      <span className="sr-only">{t("Starting your stream")}</span>
      <div data-form-row="picture" className="mt-2 md:mt-0">
        <SkeletonBlock className={clsx(TILE_ASPECT, "w-full rounded-2xl")} />
      </div>
      <div className="flex min-w-0 flex-col">
        <SkeletonField row="title" className="mt-3 md:mt-0" />
        <SkeletonField row="look" className="mt-2" />
        <SkeletonField row="order" className="mt-2" />
        <SkeletonField row="access" className="mt-2" />
        <SkeletonToggle row="comments" className="mt-4" />
        <p
          aria-hidden
          data-form-row="helper"
          className="mt-1 text-caption text-text-2"
        >
          {HELPER}
        </p>
        <Button
          kind="secondary"
          className="mt-6 w-full"
          disabled
          data-form-row="submit"
        >
          {t("Go Live")}
        </Button>
      </div>
    </div>
  );
}

export function GoLiveScreen() {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const looks = useOwnLooks(account?.username ?? null);
  const camera = useCameraPreview();
  const { start, busy, failure, openId, endOpen, clear } = useGoLive();
  const [title, setTitle] = useState("");
  const [lookId, setLookId] = useState<string | null>(null);
  const [comments, setComments] = useState(true);
  const [missingTitle, setMissingTitle] = useState(false);
  const [picking, setPicking] = useState(false);
  const [orderIds, setOrderIds] = useState<string[]>([]);
  const [ordering, setOrdering] = useState(false);
  const [access, setAccess] = useState<AccessChoice>(FREE);
  const lineup = useLineupLooks(
    access.kind === "ticketed" ? access.event.id : null,
  );
  const [choosingAccess, setChoosingAccess] = useState(false);

  const hosting = hostingAccess(account);
  if (hosting !== "allowed") {
    return (
      <CreatorPage testId="go-live" state="denied" title={t("Go Live")}>
        <PageState>
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind="denied"
            icon={Radio}
            title={
              hosting === "minor"
                ? tNow("Live is for accounts aged 18 and over")
                : tNow("Live is for designers and organisers")
            }
            body={
              hosting === "minor"
                ? tNow("You can still watch and comment.")
                : tNow(
                    "Designer and organiser accounts aged 18 and over can go live. You can still watch and comment.",
                  )
            }
            actionLabel={t("Browse Runways")}
            actionHref="/dashboard/live"
          />
        </PageState>
      </CreatorPage>
    );
  }

  const posts = looks.state.status === "ready" ? looks.state.data : [];
  // A host with no looks (an organiser) has nothing to pin or to order.
  // The running order draws on the host's looks and the line-up's.
  const pool = [
    ...posts,
    ...lineup.filter((l) => !posts.some((p) => p.id === l.id)),
  ];
  const hasLooks = looks.state.status !== "ready" || posts.length > 0;
  const hasOrder = hasLooks || pool.length > 0;
  const picked = posts.find((p) => p.id === lookId);

  const submit = async () => {
    clear();
    if (title.trim() === "") {
      setMissingTitle(true);
      return;
    }
    const stream = await start({
      title,
      lookPostId: lookId,
      lookPostIds: orderIds,
      allowComments: comments,
      eventId: access.kind === "ticketed" ? access.event.id : null,
      ticketed: access.kind === "ticketed",
      media: camera.media,
    });
    if (stream) router.push(`/dashboard/live/go/${stream.id}`);
  };

  const problem =
    failure === "no_tiers"
      ? {
          title: N_("Add a ticket tier first"),
          body: N_("A ticketed show needs at least one tier on its event."),
        }
      : failure === "no_signal"
        ? {
            title: N_("No signal from your camera"),
            body: N_("Allow the camera and try again."),
          }
        : failure === "already_active"
          ? {
              title: N_("You already have a live stream"),
              body: N_("End it before you start a new one."),
            }
          : failure === "denied"
            ? {
                title: N_(
                  "Live is for designers and organisers aged 18 and over",
                ),
                body: N_("Your account can't go live."),
              }
            : failure === "failed"
              ? {
                  title: N_("Couldn't start the stream"),
                  body: N_("Check your connection and try again."),
                }
              : null;

  return (
    <CreatorPage
      testId="go-live"
      state={busy ? "starting" : "ready"}
      title={t("Go Live")}
    >
      <PageBody className="px-page pb-10 md:px-0 md:pb-0">
        {busy ? (
          <GoLiveFormSkeleton />
        ) : (
          <form
            className={CREATOR_PICTURE_FORM_GRID}
            noValidate
            onSubmit={(e) => {
              e.preventDefault();
              void submit();
            }}
          >
            {problem ? (
              <div
                role="alert"
                data-testid="go-live-problem"
                className="mb-2 flex items-center gap-3 border-b border-border pb-3 md:col-span-2 md:mb-6"
              >
                <CircleAlert
                  size={22}
                  className="shrink-0 text-error"
                  aria-hidden
                />
                <div>
                  <p className="text-body font-semibold text-text">
                    {problem.title}
                  </p>
                  <p className="text-caption text-text-2">{problem.body}</p>
                </div>
                {failure === "already_active" && openId ? (
                  <Button
                    kind="secondary"
                    type="button"
                    className="ms-auto shrink-0"
                    onClick={() => void endOpen()}
                  >
                    {t("End Live Stream")}
                  </Button>
                ) : null}
              </div>
            ) : null}
            <Preview camera={camera} />
            <div className="flex min-w-0 flex-col">
              <div data-form-row="title" className="mt-3 md:mt-0">
                <TextField
                  label={t("Title")}
                  value={title}
                  maxLength={120}
                  error={
                    missingTitle && title.trim() === ""
                      ? t("Add a title")
                      : null
                  }
                  onChange={(e) => {
                    setTitle(e.target.value);
                    setMissingTitle(false);
                  }}
                />
              </div>
              {hasLooks ? (
                <div data-form-row="look" className="mt-2">
                  <DialogField
                    label={t("Pinned Look")}
                    value={picked ? lookLabel(picked) : "None"}
                    onOpen={() => setPicking(true)}
                  />
                </div>
              ) : null}
              {hasOrder ? (
                <div data-form-row="order" className="mt-2">
                  <DialogField
                    label={t("Running Order")}
                    value={
                      orderIds.length === 0
                        ? "None"
                        : orderIds
                            .map((oid) => pool.find((p) => p.id === oid))
                            .map((p) => (p ? lookTitle(p) : ""))
                            .join(", ")
                    }
                    onOpen={() => setOrdering(true)}
                  />
                </div>
              ) : null}
              <div data-form-row="access" className="mt-2">
                <DialogField
                  label={tNow("Who Can Watch")}
                  value={accessLabel(access)}
                  onOpen={() => setChoosingAccess(true)}
                />
              </div>
              <div
                data-toggle-row=""
                data-form-row="comments"
                className={clsx(CREATOR_TOGGLE_ROW, "mt-4")}
              >
                <MessageSquare
                  size={22}
                  className="shrink-0 text-text"
                  aria-hidden
                />
                <span className="flex-1 text-body text-text">
                  {t("Allow Comments")}
                </span>
                <Switch
                  aria-label={t("Allow Comments")}
                  checked={comments}
                  onCheckedChange={setComments}
                />
              </div>
              <p
                data-form-row="helper"
                className="mt-1 text-caption text-text-2"
              >
                {HELPER}
              </p>
              <Button
                type="submit"
                className="mt-6 w-full"
                data-form-row="submit"
              >
                {t("Go Live")}
              </Button>
            </div>
          </form>
        )}
      </PageBody>
      {choosingAccess ? (
        <AccessDialog
          open
          onOpenChange={setChoosingAccess}
          value={access}
          onSelect={setAccess}
        />
      ) : null}
      {ordering ? (
        <RunningOrderSheet
          open
          onOpenChange={setOrdering}
          initial={orderIds.flatMap((oid) => {
            const post = pool.find((p) => p.id === oid);
            return post ? [entryOfPost(post)] : [];
          })}
          candidates={pool.map(entryOfPost)}
          onSave={async (ids) => {
            setOrderIds(ids);
            return true;
          }}
        />
      ) : null}
      <LookDialog
        open={picking}
        onOpenChange={setPicking}
        looks={posts}
        value={lookId}
        onSelect={setLookId}
      />
    </CreatorPage>
  );
}
