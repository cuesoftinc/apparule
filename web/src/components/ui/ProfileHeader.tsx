"use client";

// ProfileHeader — Figma "Profile Header" (528:4038): the 72px Story Ring
// avatar with three stats (Looks, Followers, Following) 20px beside it, the
// name, a one-line bio, a meta line (city · Made to Measure · lead time) and
// two 44px buttons. Own: Edit Profile and Share Profile, the avatar with its
// add badge. Another account: Follow (or Following) and Message, the avatar
// ringed while it has a story. No primary draws the secondary button alone
// (a shopper has nothing to follow).
import clsx from "clsx";
import { MapPin, Ruler } from "lucide-react";
import { formatCount } from "@/lib/format";
import { SkeletonBlock } from "./Skeleton";
import { StoryRing, type StoryRingKind } from "./StoryRing";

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
    <button
      type="button"
      onClick={action.onClick}
      disabled={action.disabled}
      data-tone={action.tone ?? "soft"}
      className={clsx(
        "h-11 min-w-11 flex-1 whitespace-nowrap rounded-card px-5 text-[15px] font-bold leading-5",
        "transition-[background-color,transform] duration-120 ease-standard motion-reduce:transition-none",
        "enabled:active:scale-[0.98] motion-reduce:enabled:active:scale-100",
        accent
          ? "bg-accent text-on-accent enabled:hover:bg-accent-pressed enabled:active:bg-accent-pressed"
          : "bg-raised text-text enabled:hover:bg-hover enabled:active:bg-pressed",
        "disabled:cursor-not-allowed disabled:text-text-2",
      )}
    >
      {action.label}
    </button>
  );
}

function StatBody({ stat }: { stat: ProfileStat }) {
  return (
    <>
      <span className="tnum font-display text-body-lg font-bold leading-5 text-text">
        {formatCount(stat.figure)}
      </span>
      <span className="text-micro text-text-2">{stat.label}</span>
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
  const MetaIcon = metaIcon === "pin" ? MapPin : Ruler;
  return (
    <section
      aria-label="Profile"
      className={clsx("flex flex-col gap-3 px-4 pb-3 pt-2", className)}
    >
      <div className="flex items-center gap-5">
        {onAvatar ? (
          <button
            type="button"
            aria-label="Add to your story"
            onClick={onAvatar}
            className="rounded-pill"
          >
            <StoryRing kind={ring} name={name} src={avatarSrc} />
          </button>
        ) : (
          <StoryRing kind={ring} name={name} src={avatarSrc} />
        )}
        <ul className="flex min-w-0 flex-1 items-center">
          {stats.map((stat) => (
            <li key={stat.label} className="min-w-0 flex-1">
              {stat.onClick ? (
                <button
                  type="button"
                  data-testid={`stat-${stat.label.toLowerCase()}`}
                  onClick={stat.onClick}
                  aria-label={`${formatCount(stat.figure)} ${stat.label}`}
                  className="flex h-11 w-full flex-col items-center justify-center gap-0.5 rounded-card transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
                >
                  <StatBody stat={stat} />
                </button>
              ) : (
                <div
                  data-testid={`stat-${stat.label.toLowerCase()}`}
                  className="flex h-11 w-full flex-col items-center justify-center gap-0.5"
                >
                  <StatBody stat={stat} />
                </div>
              )}
            </li>
          ))}
        </ul>
      </div>
      <div className="flex flex-col gap-0.5">
        <p className="truncate font-display text-body font-bold leading-5 text-text">
          {name}
        </p>
        {bio ? (
          <p className="truncate text-body leading-[21px] text-text">{bio}</p>
        ) : null}
        {meta ? (
          <p className="flex items-center gap-1.5 text-micro text-text-2">
            <MetaIcon size={16} aria-hidden className="shrink-0" />
            <span className="truncate">{meta}</span>
          </p>
        ) : null}
      </div>
      {primary || secondary ? (
        <div className="flex gap-2">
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
      className={clsx("flex flex-col gap-3 px-4 pb-3 pt-2", className)}
    >
      <div className="flex items-center gap-5">
        <SkeletonBlock className="size-[72px] rounded-pill" />
        <div className="flex flex-1 justify-around">
          <SkeletonBlock className="h-9 w-14 rounded-card" />
          <SkeletonBlock className="h-9 w-14 rounded-card" />
          <SkeletonBlock className="h-9 w-14 rounded-card" />
        </div>
      </div>
      <SkeletonBlock className="h-4 w-36 rounded-card" />
      <SkeletonBlock className="h-3.5 w-64 max-w-full rounded-card" />
      <div className="flex gap-2">
        <SkeletonBlock className="h-11 flex-1 rounded-card" />
        <SkeletonBlock className="h-11 flex-1 rounded-card" />
      </div>
    </div>
  );
}
