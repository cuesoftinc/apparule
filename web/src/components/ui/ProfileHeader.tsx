"use client";

// ProfileHeader — Figma "Profile Header" (528:4038): the 72px Story Ring
// avatar with three stats (Looks, Followers, Following) 20px beside it, the
// name, a one-line bio, a meta line (city · Made to Measure · lead time) and
// two 44px buttons. Own: Edit Profile and Share Profile, the avatar with its
// add badge. Another account: Follow (or Following) and Message, the avatar
// ringed while it has a story. No primary draws the secondary button alone
// (a shopper has nothing to follow). From 744 (the web page) the avatar
// grows to 120 px at the left and everything else stacks beside it, left
// aligned: the stats in one row ("126 Looks"), the name, bio and meta, then
// the buttons at their own width.
import { Pressable } from "./Pressable";
import { translateMarked } from "@/i18n/marker";
import clsx from "clsx";
import { MapPin, Ruler } from "lucide-react";
import { formatCount } from "@/lib/format";
import { SkeletonBlock } from "./Skeleton";
import { StoryRing, type StoryRingKind } from "./StoryRing";
import { useT } from "@/i18n/I18nProvider";

export interface ProfileStat {
  label: string;
  figure: number;
  /** Absent: the stat is plain text (Looks). */
  onClick?: () => void;
}

export interface ProfileAction {
  label: string;
  onClick: () => void;
  /** accent: the filled Follow; soft: every other button. */
  tone?: "accent" | "soft";
  disabled?: boolean;
}

export interface ProfileHeaderProps {
  name: string;
  avatarSrc: string | null;
  ring: StoryRingKind;
  /** Own avatar: opens the story creator (the add badge). */
  onAvatar?: () => void;
  stats: ProfileStat[];
  bio?: string;
  meta?: string;
  metaIcon?: "ruler" | "pin";
  primary?: ProfileAction;
  secondary?: ProfileAction;
  className?: string;
}

function ActionButton({ action }: { action: ProfileAction }) {
  const accent = action.tone === "accent";
  return (
    <Pressable
      type="button"
      onClick={action.onClick}
      disabled={action.disabled}
      data-tone={action.tone ?? "soft"}
      className={clsx(
        "h-11 min-w-11 flex-1 cursor-pointer whitespace-nowrap rounded-card px-5 text-[15px] font-bold leading-5 md:min-w-[160px] md:flex-none md:px-6",
        "transition-[background-color,transform] duration-120 ease-standard motion-reduce:transition-none",
        "enabled:active:scale-[0.98] motion-reduce:enabled:active:scale-100",
        accent
          ? "bg-accent text-on-accent enabled:hover:bg-accent-pressed enabled:active:bg-accent-pressed"
          : "bg-raised text-text enabled:hover:bg-hover enabled:active:bg-pressed",
        "disabled:cursor-not-allowed disabled:text-text-2",
      )}
    >
      {action.label}
    </Pressable>
  );
}

function StatBody({ stat }: { stat: ProfileStat }) {
  return (
    <>
      <span className="tnum font-display text-body-lg font-bold leading-5 text-text">
        {formatCount(stat.figure)}
      </span>
      <span className="text-micro text-text-2 md:text-body">{stat.label}</span>
    </>
  );
}

export function ProfileHeader({
  name,
  avatarSrc,
  ring,
  onAvatar,
  stats,
  bio,
  meta,
  metaIcon = "ruler",
  primary,
  secondary,
  className,
}: ProfileHeaderProps) {
  const t = useT();
  const MetaIcon = metaIcon === "pin" ? MapPin : Ruler;
  return (
    <section
      aria-label={t("Profile")}
      className={clsx(
        "flex flex-col gap-3 px-4 pb-3 pt-2",
        "md:grid md:grid-cols-[auto_minmax(0,1fr)] md:content-start md:gap-x-10 md:gap-y-4 md:px-0 md:pb-6 md:pt-0",
        className,
      )}
    >
      <div className="flex items-center gap-5 md:contents">
        {onAvatar ? (
          <Pressable
            type="button"
            aria-label={t("Add to your story")}
            onClick={onAvatar}
            className="cursor-pointer self-start rounded-pill transition-opacity duration-120 ease-standard hover:opacity-90 active:opacity-80 motion-reduce:transition-none md:row-span-3"
          >
            <StoryRing kind={ring} name={name} src={avatarSrc} wide />
          </Pressable>
        ) : (
          <StoryRing
            kind={ring}
            name={name}
            src={avatarSrc}
            wide
            className="md:row-span-3 md:self-start"
          />
        )}
        <ul className="flex min-w-0 flex-1 items-center md:col-start-2 md:row-start-1 md:flex-none md:gap-2 md:-ms-3">
          {stats.map((stat) => (
            <li key={stat.label} className="min-w-0 flex-1 md:flex-none">
              {stat.onClick ? (
                <Pressable
                  type="button"
                  data-testid={`stat-${stat.label.toLowerCase()}`}
                  onClick={stat.onClick}
                  aria-label={`${formatCount(stat.figure)} ${translateMarked(stat.label)}`}
                  className="flex h-11 w-full cursor-pointer flex-col items-center justify-center gap-0.5 rounded-card transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:flex-row md:items-baseline md:gap-1.5 md:px-3"
                >
                  <StatBody stat={stat} />
                </Pressable>
              ) : (
                <div
                  data-testid={`stat-${stat.label.toLowerCase()}`}
                  className="flex h-11 w-full flex-col items-center justify-center gap-0.5 md:flex-row md:items-baseline md:gap-1.5 md:px-3"
                >
                  <StatBody stat={stat} />
                </div>
              )}
            </li>
          ))}
        </ul>
      </div>
      <div className="flex flex-col gap-0.5 md:col-start-2 md:row-start-2 md:max-w-[560px] md:gap-1">
        <p className="truncate font-display text-body font-bold leading-5 text-text md:text-body-lg">
          {name}
        </p>
        {bio ? (
          <p className="truncate text-body leading-[21px] text-text md:whitespace-normal">
            {bio}
          </p>
        ) : null}
        {meta ? (
          <p className="flex items-center gap-1.5 text-micro text-text-2">
            <MetaIcon size={16} aria-hidden className="shrink-0" />
            <span className="truncate">{meta}</span>
          </p>
        ) : null}
      </div>
      {primary || secondary ? (
        <div className="flex gap-2 md:col-start-2 md:row-start-3">
          {primary ? <ActionButton action={primary} /> : null}
          {secondary ? <ActionButton action={secondary} /> : null}
        </div>
      ) : null}
    </section>
  );
}

/** The loading drawing: the loaded layout's geometry in skeleton blocks. */
export function ProfileHeaderSkeleton({ className }: { className?: string }) {
  return (
    <div
      aria-hidden
      data-testid="profile-header-skeleton"
      className={clsx(
        "flex flex-col gap-3 px-4 pb-3 pt-2",
        "md:grid md:grid-cols-[auto_minmax(0,1fr)] md:content-start md:gap-x-10 md:gap-y-4 md:px-0 md:pb-6 md:pt-0",
        className,
      )}
    >
      <div className="flex items-center gap-5 md:contents">
        <SkeletonBlock className="size-[72px] rounded-pill md:row-span-3 md:size-[120px]" />
        <div className="flex flex-1 justify-around md:col-start-2 md:row-start-1 md:h-11 md:flex-none md:items-center md:justify-start md:gap-8">
          <SkeletonBlock className="h-9 w-14 rounded-card md:h-5 md:w-20" />
          <SkeletonBlock className="h-9 w-14 rounded-card md:h-5 md:w-24" />
          <SkeletonBlock className="h-9 w-14 rounded-card md:h-5 md:w-24" />
        </div>
      </div>
      <div className="flex flex-col gap-3 md:col-start-2 md:row-start-2 md:gap-2">
        <SkeletonBlock className="h-4 w-36 rounded-card" />
        <SkeletonBlock className="h-3.5 w-64 max-w-full rounded-card" />
      </div>
      <div className="flex gap-2 md:col-start-2 md:row-start-3">
        <SkeletonBlock className="h-11 flex-1 rounded-card md:w-40 md:flex-none" />
        <SkeletonBlock className="h-11 flex-1 rounded-card md:w-40 md:flex-none" />
      </div>
    </div>
  );
}
