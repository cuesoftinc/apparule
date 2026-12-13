"use client";

// UserRow — design.md §8.2b: avatar 32/44 + username + meta line ·
// trailing: Follow (gradient) / Following (quiet) / none. MI-7: Follow
// morphs 150ms to quiet "Following"; unfollow only via confirm (the view
// opens the confirm sheet — this row never unfollows directly).
import { Pressable } from "./Pressable";
import clsx from "clsx";
import { ListRow } from "./ListRow";
import { Avatar } from "./Avatar";
import { useT } from "@/i18n/I18nProvider";

export type UserRowTrailing = "follow" | "following" | "none";

export interface UserRowProps {
  username: string;
  /** Display name shown as the row title (defaults to the username). */
  name?: string;
  meta?: string;
  avatarUrl?: string | null;
  avatarSize?: 32 | 40 | 44;
  verified?: boolean;
  trailing?: UserRowTrailing;
  onFollow?: () => void;
  /** "Following" tap → the view's unfollow confirm sheet (MI-7). */
  onFollowingTap?: () => void;
  onOpen?: () => void;
  className?: string;
}

const PILL =
  "h-8 shrink-0 cursor-pointer whitespace-nowrap rounded-pill px-4 text-micro font-semibold transition-[color,background-color,border-color,transform] duration-150 ease-standard motion-reduce:transition-none";

export function UserRow({
  username,
  name,
  meta,
  avatarUrl,
  avatarSize = 44,
  verified = false,
  trailing = "none",
  onFollow,
  onFollowingTap,
  onOpen,
  className,
}: UserRowProps) {
  const t = useT();
  const action =
    trailing === "follow" ? (
      <Pressable
        type="button"
        onClick={onFollow}
        className={clsx(
          PILL,
          "border border-border text-text hover:bg-hover active:bg-pressed",
        )}
      >
        {t("Follow")}
      </Pressable>
    ) : trailing === "following" ? (
      <Pressable
        type="button"
        onClick={onFollowingTap}
        className={clsx(
          PILL,
          "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100",
        )}
      >
        {t("Following")}
      </Pressable>
    ) : null;
  return (
    <ListRow
      data-trailing={trailing}
      className={className}
      onOpen={onOpen}
      leading={
        <Avatar
          size={avatarSize}
          name={username}
          src={avatarUrl}
          verified={verified}
        />
      }
      title={name ?? username}
      meta={meta}
      trailing={action}
    />
  );
}
