"use client";

// Group Info — pages.md DM7 as the web's side panel (Figma 05-30 to 05-33): the
// stacked photos, name and "12 members · Created by …", Add People (owner),
// Mute Notifications, the members with their role and options, Leave Group
// and Report Group. Loading, Error and No Access are states of the panel.
import { ButtonLink } from "@/components/ui/Button";
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import {
  Bell,
  ChevronLeft,
  CircleAlert,
  Ellipsis,
  Flag,
  Plus,
  X,
} from "@/components/icons";
import { useState } from "react";
import type { Conversation } from "@/models";
import { Button } from "@/components/ui/Button";
import { MenuItem, Popover } from "@/components/ui/Popover";
import { Switch } from "@/components/ui/Switch";
import { MESSAGES_FRAME } from "./messages-frame";
import { Face, RoundButton } from "./parts";
import { useT } from "@/i18n/I18nProvider";

export interface GroupInfoPanelProps {
  conversation: Conversation | null;
  loading: boolean;
  failed: boolean;
  viewerId: string | null;
  onBack: () => void;
  onRetry: () => void;
  onAdd: () => void;
  onMute: (muted: boolean) => void;
  onLeave: () => void;
  onRemove: (accountId: string) => void;
  onReport: () => void;
}

// From 1280 the panel sits beside the chat, so its control closes it (X);
// below that it covers the chat and its arrow goes back to it.
function PanelHeader({ onBack }: { onBack: () => void }) {
  const t = useT();
  return (
    <header
      className={clsx(
        "flex h-11 shrink-0 items-center justify-between px-5 md:border-b md:border-border",
        MESSAGES_FRAME.bar,
      )}
    >
      <span className="flex w-20 items-center">
        <RoundButton
          label={t("Back to chat")}
          className="-ms-3 xl:hidden"
          onClick={onBack}
        >
          <ChevronLeft size={24} aria-hidden />
        </RoundButton>
        <RoundButton
          label={t("Close Group Info")}
          className="-ms-3 max-xl:hidden"
          onClick={onBack}
        >
          <X size={22} aria-hidden />
        </RoundButton>
      </span>
      <h2 className="font-display text-body-lg font-bold leading-[22px] text-text">
        {t("Group Info")}
      </h2>
      <span className="w-20" />
    </header>
  );
}

const ITEM =
  "flex h-12 w-full items-center gap-3 px-page text-start text-body transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

export function GroupInfoPanel({
  conversation,
  loading,
  failed,
  viewerId,
  onBack,
  onRetry,
  onAdd,
  onMute,
  onLeave,
  onRemove,
  onReport,
}: GroupInfoPanelProps) {
  const t = useT();
  const [confirmLeave, setConfirmLeave] = useState(false);
  const shell = clsx(
    "flex min-h-0 flex-1 flex-col pt-6",
    MESSAGES_FRAME.paneTop,
  );

  if (loading) {
    return (
      <section aria-label={t("Group info")} className={shell}>
        <PanelHeader onBack={onBack} />
        <div
          role="status"
          aria-label={t("Loading group")}
          data-testid="group-skeleton"
          className="flex flex-col items-center gap-3 pt-6"
        >
          <span className="size-24 rounded-pill bg-border" />
          <span className="h-3 w-32 rounded-pill bg-border" />
          <span className="h-2.5 w-48 rounded-pill bg-border" />
          {[0, 1, 2].map((i) => (
            <span
              key={i}
              className="mt-3 flex w-full items-center gap-3 px-page"
            >
              <span className="size-11 rounded-pill bg-border" />
              <span className="h-2.5 w-28 rounded-pill bg-border" />
            </span>
          ))}
        </div>
      </section>
    );
  }
  if (failed || !conversation) {
    return (
      <section aria-label={t("Group info")} className={shell}>
        <PanelHeader onBack={onBack} />
        <div
          role="alert"
          className="flex flex-1 flex-col items-center justify-center gap-2 px-6 text-center"
        >
          <span className="grid size-[60px] place-items-center rounded-pill bg-raised text-error">
            <CircleAlert size={24} aria-hidden />
          </span>
          <p className="font-display text-body-lg font-bold text-text">
            {t("Couldn’t load this group")}
          </p>
          <p className="text-body text-text-2">
            {t("Check your connection and try again.")}
          </p>
          <Button size="sm" className="mt-2" onClick={onRetry}>
            {t("Try Again")}
          </Button>
        </div>
      </section>
    );
  }
  if (conversation.locked) {
    return (
      <section aria-label={t("Group info")} className={shell}>
        <PanelHeader onBack={onBack} />
        <div
          role="status"
          data-testid="group-no-access"
          className="flex flex-1 flex-col items-center justify-center gap-2 px-6 text-center"
        >
          <p className="font-display text-body-lg font-bold text-text">
            {t("You’re no longer in this group")}
          </p>
          <p className="max-w-72 text-body text-text-2">
            {t("You can’t see its members or messages anymore.")}
          </p>
          <ButtonLink
            kind="secondary"
            size="md"
            href="/dashboard/messages"
            className="mt-2"
          >
            {t("Back to Messages")}
          </ButtonLink>
        </div>
      </section>
    );
  }

  const active = conversation.members.filter((m) => m.state === "active");
  const me = active.find((m) => m.account.id === viewerId);
  const owner = active.find((m) => m.role === "owner");
  const others = [
    ...active.filter((m) => m.role === "owner" && m.account.id !== viewerId),
    ...active.filter((m) => m.role !== "owner" && m.account.id !== viewerId),
  ];
  const viewerIsOwner = me?.role === "owner";
  const faces = active.filter((m) => m.account.id !== viewerId).slice(0, 2);
  const title =
    conversation.title ?? others.map((m) => m.account.display_name).join(", ");

  return (
    <section
      aria-label={t("Group info")}
      data-testid="group-info"
      className={shell}
    >
      <PanelHeader onBack={onBack} />
      <div className="min-h-0 flex-1 overflow-y-auto">
        <div className="flex flex-col items-center gap-1 pb-4 pt-3">
          <span className="relative size-24" data-lead="group">
            {faces[0] ? (
              <span className="absolute start-0 top-0">
                <Face
                  src={faces[0].account.avatar_url}
                  name={faces[0].account.display_name}
                  size={64}
                />
              </span>
            ) : null}
            {faces[1] ? (
              <span className="absolute start-8 top-8">
                <Face
                  src={faces[1].account.avatar_url}
                  name={faces[1].account.display_name}
                  size={64}
                  ringed
                />
              </span>
            ) : null}
          </span>
          <p className="font-display text-body-lg font-medium leading-[22px] text-text">
            {title}
          </p>
          <p className="text-micro text-text-2">
            {active.length} {t("members · Created by")}{" "}
            {owner?.account.display_name ?? t("an Apparule account")}
          </p>
        </div>
        {viewerIsOwner ? (
          <Pressable
            type="button"
            className={`${ITEM} text-text`}
            onClick={onAdd}
          >
            <Plus size={20} aria-hidden />

            {t("Add People")}
          </Pressable>
        ) : null}
        <div className="flex items-center pe-4">
          <span className="flex h-12 flex-1 items-center gap-3 px-page text-body text-text">
            <Bell size={20} aria-hidden />

            {t("Mute Notifications")}
          </span>
          <Switch
            aria-label={t("Mute Notifications")}
            checked={Boolean(conversation.muted_until)}
            onCheckedChange={onMute}
          />
        </div>
        <h3 className="flex h-12 items-center px-page font-display text-body font-bold text-text">
          {t("Members")}
        </h3>
        <ul className="flex flex-col px-page">
          {others.map((m) => (
            <li
              key={m.account.id}
              data-testid="member-row"
              className="flex items-center gap-3 py-2"
            >
              <Face
                src={m.account.avatar_url}
                name={m.account.display_name}
                size={44}
              />
              <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                <span className="truncate text-body font-semibold text-text">
                  {m.account.display_name}
                </span>
                <span className="truncate text-micro text-text-2">
                  {m.role === "owner" ? t("Group owner") : t("Member")}
                </span>
              </span>
              {m.role === "owner" ? (
                <span className="shrink-0 rounded-pill bg-ground px-3 py-1 text-micro font-semibold text-text">
                  {t("Owner")}
                </span>
              ) : null}
              {viewerIsOwner && m.role !== "owner" ? (
                <Popover
                  trigger={
                    <RoundButton
                      label={t("Member options for {displayName}", {
                        displayName: m.account.display_name,
                      })}
                    >
                      <Ellipsis size={24} aria-hidden />
                    </RoundButton>
                  }
                >
                  <MenuItem
                    label={t("Remove From Group")}
                    icon={X}
                    destructive
                    onSelect={() => onRemove(m.account.id)}
                  />
                </Popover>
              ) : viewerIsOwner ? (
                // the options column only exists for the group's owner, so
                // for everyone else the rows end on the switch's edge
                <span className="size-11 shrink-0" aria-hidden="true" />
              ) : null}
            </li>
          ))}
        </ul>
        <Pressable
          type="button"
          className={`${ITEM} text-text`}
          onClick={() => setConfirmLeave(true)}
        >
          <X size={20} aria-hidden />

          {t("Leave Group")}
        </Pressable>
        <Pressable
          type="button"
          className={`${ITEM} text-error`}
          onClick={onReport}
        >
          <Flag size={20} aria-hidden />

          {t("Report Group")}
        </Pressable>
      </div>
      <RadixDialog.Root open={confirmLeave} onOpenChange={setConfirmLeave}>
        <RadixDialog.Portal>
          <RadixDialog.Overlay className="fixed inset-0 z-40 bg-scrim/40" />
          <RadixDialog.Content
            aria-describedby={undefined}
            className="fixed start-[calc(50%+var(--rail-half))] top-1/2 z-40 flex w-[min(360px,calc(100vw-32px))] -translate-x-1/2 rtl:translate-x-1/2 -translate-y-1/2 flex-col gap-4 rounded-3xl bg-bg-elev p-6 shadow-lg"
          >
            <RadixDialog.Title className="font-display text-body-lg font-bold text-text">
              {t("Leave this group?")}
            </RadixDialog.Title>
            <p className="text-body text-text-2">
              {t("You won’t get new messages from it.")}
            </p>
            <div className="flex gap-2">
              <Button
                kind="secondary"
                className="flex-1"
                onClick={() => setConfirmLeave(false)}
              >
                {t("Cancel")}
              </Button>
              <Button
                kind="destructive"
                className="flex-1"
                onClick={() => {
                  setConfirmLeave(false);
                  onLeave();
                }}
              >
                {t("Leave Group")}
              </Button>
            </div>
          </RadixDialog.Content>
        </RadixDialog.Portal>
      </RadixDialog.Root>
    </section>
  );
}
