"use client";

// New Message, New Group and Add People — Figma 05-21 to 05-29, one centred
// card in three modes. New Message picks one person (the Chat action starts
// the chat) with a Create a Group row; New Group names the group and takes up
// to 31 others; Add People adds to an existing group. The list is the people
// you follow, or a name search; Loading, Empty, Error, and the group limits
// (Creating, Couldn’t create, You can only add people you follow) are states
// of the same card.
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import {
  ChevronLeft,
  CircleAlert,
  Search,
  SlidersHorizontal,
  Users,
  X,
  type LucideIcon,
} from "lucide-react";
import { useRef, useState } from "react";
import type { Conversation, Recipient } from "@/models";
import { Button } from "@/components/ui/Button";
import { useRecipients } from "@/controllers/use-recipients";
import {
  GROUP_LIMIT,
  useCreateConversation,
} from "@/controllers/use-create-conversation";
import { Face, RoundButton } from "./parts";
import { SearchClearButton } from "@/components/ui/SearchClearButton";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export type PeopleMode = "message" | "group" | "add";

export interface PeopleDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  mode: PeopleMode;
  /** Add People: the group and the account ids already in it. */
  groupId?: string;
  current?: string[];
  onCreated: (conversation: Conversation) => void;
}

function subtitle(r: Recipient): string {
  const lead = r.account.is_designer
    ? tNow("Designer")
    : `@${r.account.username}`;
  return r.city ? `${lead} · ${r.city}` : lead;
}

export function Chip({
  person,
  onRemove,
}: {
  person: Recipient;
  onRemove: () => void;
}) {
  const t = useT();
  return (
    <span
      data-testid="person-chip"
      className="inline-flex h-8 items-center gap-1.5 rounded-pill bg-accent-tint ps-1 pe-2 text-caption font-semibold text-text"
    >
      <Face
        src={person.account.avatar_url}
        name={person.account.display_name}
        size={24}
      />
      {person.account.display_name}
      <Pressable
        type="button"
        aria-label={t("Remove {displayName}", {
          displayName: person.account.display_name,
        })}
        onClick={onRemove}
        className="grid size-5 place-items-center rounded-pill text-text-2 hover:bg-hover active:bg-pressed"
      >
        <X size={14} aria-hidden />
      </Pressable>
    </span>
  );
}

function Notice({
  title,
  body,
  action,
  tone = "accent",
  icon: Glyph = Users,
}: {
  title: string;
  body: string;
  action?: React.ReactNode;
  tone?: "accent" | "error";
  /** The accent glyph; Figma draws Search for no match and Users for no one to add. */
  icon?: LucideIcon;
}) {
  return (
    <div
      role={tone === "error" ? "alert" : "status"}
      className="flex flex-col items-center gap-2 px-6 py-8 text-center"
    >
      <span
        className={clsx(
          "grid size-12 place-items-center rounded-pill",
          tone === "error"
            ? "bg-raised text-error"
            : "bg-accent-tint text-accent",
        )}
      >
        {tone === "error" ? (
          <CircleAlert size={22} aria-hidden />
        ) : (
          <Glyph size={22} aria-hidden />
        )}
      </span>
      <p className="font-display text-body-lg font-bold text-text">{title}</p>
      <p className="max-w-72 text-body text-text-2">{body}</p>
      {action}
    </div>
  );
}

export function PeopleDialog({
  open,
  onOpenChange,
  mode: initialMode,
  groupId,
  current = [],
  onCreated,
}: PeopleDialogProps) {
  const t = useT();
  const [mode, setMode] = useState<PeopleMode>(initialMode);
  const [selected, setSelected] = useState<Recipient[]>([]);
  const [query, setQuery] = useState("");
  const [name, setName] = useState("");
  const [designersOnly, setDesignersOnly] = useState(false);
  const { status, create, addTo, reset } = useCreateConversation();
  const people = useRecipients(query, open);
  const returnFocus = useRef<HTMLElement | null>(null);

  const group = mode !== "message";
  const taken = new Set([...current, ...selected.map((s) => s.account.id)]);
  const listed = people.items.filter(
    (r) =>
      (!designersOnly || r.account.is_designer) &&
      (!group || !taken.has(r.account.id)),
  );
  const searching = query.trim() !== "";

  const toggle = (r: Recipient) => {
    setSelected((prev) => {
      const at = prev.findIndex((p) => p.account.id === r.account.id);
      if (at >= 0) return prev.filter((_, i) => i !== at);
      if (!group) return [r];
      return prev.length + 1 + current.length < GROUP_LIMIT
        ? [...prev, r]
        : prev;
    });
  };

  const close = (next: boolean) => {
    onOpenChange(next);
    if (!next) {
      setMode(initialMode);
      setSelected([]);
      setQuery("");
      setName("");
      setDesignersOnly(false);
      reset();
    }
  };

  const ready =
    mode === "message"
      ? selected.length >= 1
      : mode === "group"
        ? selected.length >= 2 && name.trim() !== ""
        : selected.length >= 1;

  const submit = async () => {
    if (!ready || status === "working") return;
    const ids = selected.map((s) => s.account.id);
    const conversation =
      mode === "add" && groupId
        ? await addTo(groupId, ids)
        : await create(ids, mode === "group" ? name.trim() : undefined);
    if (conversation) {
      onCreated(conversation);
      close(false);
    }
  };

  const title =
    mode === "message"
      ? tNow("New Message")
      : mode === "group"
        ? tNow("New Group")
        : tNow("Add People");
  const action =
    mode === "message"
      ? tNow("Chat")
      : mode === "group"
        ? tNow("Create")
        : tNow("Add");
  const backToMessage = mode === "group" && initialMode === "message";

  return (
    <RadixDialog.Root open={open} onOpenChange={close}>
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-40 bg-scrim/40 motion-reduce:animate-none" />
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="people-dialog"
          data-mode={mode}
          onOpenAutoFocus={() => {
            returnFocus.current =
              document.activeElement instanceof HTMLElement
                ? document.activeElement
                : null;
          }}
          onCloseAutoFocus={(e) => {
            e.preventDefault();
            const opener = returnFocus.current;
            returnFocus.current = null;
            if (opener?.isConnected) opener.focus();
          }}
          className="fixed start-[calc(50%+var(--rail-half))] top-1/2 z-40 flex h-[min(585px,calc(100dvh-32px))] w-[min(540px,calc(100vw-32px))] -translate-x-1/2 -translate-y-1/2 flex-col overflow-hidden rounded-[24px] bg-bg-elev px-4 pb-4 pt-4 shadow-lg"
        >
          <header className="flex h-11 shrink-0 items-center justify-between">
            {backToMessage ? (
              <RoundButton
                label={t("Back")}
                className="-ms-1"
                onClick={() => setMode("message")}
              >
                <ChevronLeft size={24} aria-hidden />
              </RoundButton>
            ) : (
              <span className="-ms-1 flex">
                {/* the phone's sheet arrow; from 744 a modal closes with X */}
                <RoundButton
                  label={t("Back")}
                  className="md:hidden"
                  onClick={() => close(false)}
                >
                  <ChevronLeft size={24} aria-hidden />
                </RoundButton>
                <RoundButton
                  label={t("Close")}
                  className="max-md:hidden"
                  onClick={() => close(false)}
                >
                  <X size={22} aria-hidden />
                </RoundButton>
              </span>
            )}
            <RadixDialog.Title className="font-display text-[17px] font-bold leading-[22px] text-text">
              {title}
            </RadixDialog.Title>
            <Pressable
              type="button"
              disabled={!ready || status === "working"}
              onClick={() => void submit()}
              className="min-w-11 rounded-card px-2 py-2.5 text-[15px] font-bold text-accent-text transition-colors duration-120 ease-standard enabled:hover:bg-hover enabled:active:bg-pressed disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
            >
              {action}
            </Pressable>
          </header>

          {status === "working" ? (
            <div
              role="status"
              data-testid="people-working"
              className="flex flex-1 items-center justify-center text-body text-text-2"
            >
              {mode === "group" ? t("Creating your group…") : t("One moment…")}
            </div>
          ) : status === "limited" ? (
            <div className="flex flex-1 items-center justify-center">
              <Notice
                title={t("You can only add people you follow")}
                body={t("Accounts under 18 can add only people they follow.")}
                action={
                  <Button
                    kind="tonal"
                    size="sm"
                    className="mt-1"
                    onClick={reset}
                  >
                    {t("Back")}
                  </Button>
                }
              />
            </div>
          ) : status === "failed" ? (
            <div className="flex flex-1 items-center justify-center">
              <Notice
                tone="error"
                title={
                  mode === "group"
                    ? t("Couldn’t create the group")
                    : t("Couldn’t send")
                }
                body={t("Check your connection and try again.")}
                action={
                  <Button
                    size="sm"
                    className="mt-1"
                    onClick={() => void submit()}
                  >
                    {t("Try Again")}
                  </Button>
                }
              />
            </div>
          ) : (
            <>
              {mode === "group" ? (
                <div className="shrink-0 pt-3">
                  <label
                    htmlFor="group-name"
                    className="text-micro font-semibold text-text"
                  >
                    {t("Group Name")}
                  </label>
                  <input
                    id="group-name"
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    maxLength={60}
                    className="mt-2 block h-9 w-full border-b border-border bg-transparent text-body text-text outline-none focus:border-accent"
                  />
                  <p className="mt-3 text-micro text-text-2">
                    {t("Members (")}
                    {selected.length + 1 + current.length} {t("of")}{" "}
                    {GROUP_LIMIT})
                  </p>
                </div>
              ) : null}
              {mode === "message" || selected.length > 0 ? (
                <div className="flex shrink-0 flex-wrap items-center gap-2 pb-2 pt-3">
                  {mode === "message" ? (
                    <span className="text-body text-text-2">{t("To")}</span>
                  ) : null}
                  {selected.map((s) => (
                    <Chip
                      key={s.account.id}
                      person={s}
                      onRemove={() => toggle(s)}
                    />
                  ))}
                </div>
              ) : null}
              <div className="mt-1 flex h-11 shrink-0 items-center gap-2 rounded-card bg-raised ps-3 pe-1 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent">
                <Search
                  size={20}
                  aria-hidden
                  className="shrink-0 text-text-2"
                />
                <input
                  type="text"
                  role="searchbox"
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  placeholder={
                    group ? t("Add people you follow") : t("Search people")
                  }
                  aria-label={t("Search people")}
                  autoComplete="off"
                  enterKeyHint="search"
                  className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
                />
                {query.length > 0 ? (
                  <SearchClearButton onClear={() => setQuery("")} />
                ) : null}
                <Pressable
                  type="button"
                  aria-label={t("Show designers only")}
                  aria-pressed={designersOnly}
                  onClick={() => setDesignersOnly((v) => !v)}
                  className={clsx(
                    "grid size-11 shrink-0 place-items-center rounded-pill transition-colors duration-120 ease-standard motion-reduce:transition-none",
                    designersOnly
                      ? "bg-accent-tint text-accent-text"
                      : "text-text hover:bg-hover active:bg-pressed",
                  )}
                >
                  <SlidersHorizontal size={20} aria-hidden />
                </Pressable>
              </div>
              <div className="min-h-0 flex-1 overflow-y-auto">
                {mode === "message" && !searching ? (
                  <>
                    <Pressable
                      type="button"
                      onClick={() => setMode("group")}
                      className="mt-1 flex h-12 w-full items-center gap-3 rounded-card px-1 text-start text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
                    >
                      <Users size={20} aria-hidden />

                      {t("Create a Group")}
                    </Pressable>
                    <p className="px-1 pb-1 pt-3 font-display text-body font-bold text-text">
                      {t("People You Follow")}
                    </p>
                  </>
                ) : searching ? (
                  <p className="px-1 pb-1 pt-3 font-display text-body font-bold text-text">
                    {t("Results")}
                  </p>
                ) : null}
                {people.loading ? (
                  <div
                    role="status"
                    aria-label={t("Loading people")}
                    className="flex flex-col"
                  >
                    {Array.from({ length: 4 }, (_, i) => (
                      <div
                        key={i}
                        aria-hidden="true"
                        data-testid="person-skeleton"
                        className="flex h-16 items-center gap-3 px-1"
                      >
                        <span className="size-11 shrink-0 rounded-pill bg-border" />
                        <span className="flex flex-col gap-2">
                          <span className="h-2.5 w-24 rounded-pill bg-border" />
                          <span className="h-2.5 w-32 rounded-pill bg-border" />
                        </span>
                      </div>
                    ))}
                  </div>
                ) : people.error ? (
                  <Notice
                    tone="error"
                    title={t("Couldn’t load results")}
                    body={t("Check your connection and try again.")}
                    action={
                      <Button size="sm" className="mt-1" onClick={people.retry}>
                        {t("Try Again")}
                      </Button>
                    }
                  />
                ) : listed.length === 0 ? (
                  searching || designersOnly ? (
                    <Notice
                      icon={Search}
                      title={t("No accounts match")}
                      body={t("Check the spelling or try another name.")}
                    />
                  ) : (
                    <Notice
                      title={t("No people to add yet")}
                      body={t("Follow people to add them to your group.")}
                    />
                  )
                ) : (
                  <ul className="flex flex-col">
                    {listed.map((r) => {
                      const picked = selected.some(
                        (s) => s.account.id === r.account.id,
                      );
                      return (
                        <li key={r.account.id}>
                          <Pressable
                            type="button"
                            aria-pressed={picked}
                            onClick={() => toggle(r)}
                            className={clsx(
                              "flex h-16 w-full items-center gap-3 rounded-card px-1 text-start transition-colors duration-120 ease-standard motion-reduce:transition-none",
                              picked
                                ? "bg-accent-tint"
                                : "hover:bg-hover active:bg-pressed",
                            )}
                          >
                            <Face
                              src={r.account.avatar_url}
                              name={r.account.display_name}
                              size={44}
                            />
                            <span className="flex min-w-0 flex-col gap-0.5">
                              <span className="truncate font-display text-body font-bold text-text">
                                {r.account.display_name}
                              </span>
                              <span className="truncate text-micro text-text-2">
                                {subtitle(r)}
                              </span>
                            </span>
                          </Pressable>
                        </li>
                      );
                    })}
                  </ul>
                )}
              </div>
            </>
          )}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
