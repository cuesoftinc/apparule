"use client";

// Chat header — Figma Header (56 px, hairline under): back (only while the
// inbox is not beside the chat), the photo or the
// stacked group photos, name over a status line (Active now, Message request,
// Request sent, or "12 members"), and the more control. A group's more
// control opens Group Info; a direct chat's opens View Profile, Report, Block, Delete Conversation.
import {
  ChevronLeft,
  Ellipsis,
  Flag,
  Ban,
  Trash2,
  User,
} from "@/components/icons";
import Link from "next/link";
import type { AccountRef } from "@/models";
import { MenuItem, Popover } from "@/components/ui/Popover";
import { MESSAGES_FRAME } from "./messages-frame";
import { Face, RoundButton } from "./parts";
import { useT } from "@/i18n/I18nProvider";

export interface ChatHeaderProps {
  title: string;
  status: string;
  people: AccountRef[];
  group: boolean;
  /** The other person of a direct chat, for View Profile. */
  profileHref?: string;
  onBack: () => void;
  onInfo?: () => void;
  onReport?: () => void;
  onBlock?: () => void;
  onDelete?: () => void;
}

export function ChatHeader({
  title,
  status,
  people,
  group,
  profileHref,
  onBack,
  onInfo,
  onReport,
  onBlock,
  onDelete,
}: ChatHeaderProps) {
  const t = useT();
  const lead =
    group && people.length >= 2 ? (
      <span className="relative size-8 shrink-0" data-lead="group">
        <span className="absolute start-0 top-0">
          <Face
            src={people[0]!.avatar_url}
            name={people[0]!.display_name}
            size={22}
          />
        </span>
        <span className="absolute start-2.5 top-2.5">
          <Face
            src={people[1]!.avatar_url}
            name={people[1]!.display_name}
            size={22}
            ringed
          />
        </span>
      </span>
    ) : (
      <Face src={people[0]?.avatar_url} name={title} size={32} />
    );
  return (
    <header className="flex h-14 shrink-0 items-center gap-1 border-b border-border bg-bg ps-1 pe-2 backdrop-blur-[12px] min-[880px]:gap-2 min-[880px]:ps-4">
      <RoundButton
        label={t("Back")}
        className={MESSAGES_FRAME.backToInbox}
        onClick={onBack}
      >
        <ChevronLeft size={24} aria-hidden />
      </RoundButton>
      {lead}
      <div className="flex min-w-0 flex-1 flex-col ps-1">
        <h2 className="truncate text-body font-semibold text-text">{title}</h2>
        <p className="truncate text-micro text-text-2">{status}</p>
      </div>
      {group ? (
        <RoundButton label={t("Group info")} onClick={onInfo}>
          <Ellipsis size={24} aria-hidden />
        </RoundButton>
      ) : (
        <Popover
          trigger={
            <RoundButton label={t("More options")}>
              <Ellipsis size={24} aria-hidden />
            </RoundButton>
          }
        >
          {profileHref ? (
            <Link
              href={profileHref}
              role="menuitem"
              className="flex w-full items-center gap-3 px-4 py-2.5 text-start text-body text-text hover:bg-border/30"
            >
              <User size={18} aria-hidden className="shrink-0" />

              {t("View Profile")}
            </Link>
          ) : null}
          <MenuItem
            icon={Flag}
            label={t("Report")}
            onSelect={onReport}
            destructive
          />
          <MenuItem
            icon={Ban}
            label={t("Block")}
            onSelect={onBlock}
            destructive
          />
          <MenuItem
            icon={Trash2}
            label={t("Delete Conversation")}
            onSelect={onDelete}
            destructive
          />
        </Popover>
      )}
    </header>
  );
}
