"use client";

// Inbox pane — pages.md DM1 and DM2 on the web: Messages title with the
// compose control, search (names in the list; the filter shows unread only),
// the Primary and Requests segments, then the rows or the state: loading
// skeleton, empty, error. The Requests folder opens with the "Keep payments
// in Apparule" banner row.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  Bell,
  CircleAlert,
  Mail,
  MessagesSquare,
  Search,
  Send,
  SlidersHorizontal,
  SquarePen,
} from "lucide-react";
import { useRouter } from "next/navigation";
import type { InboxItem } from "@/models";
import type { InboxFolder } from "@/models/repositories/messages-repo";
import { Button } from "@/components/ui/Button";
import { SearchClearButton } from "@/components/ui/SearchClearButton";
import { ConversationRow, ConversationRowSkeleton } from "./ConversationRow";
import { MESSAGES_FRAME } from "./messages-frame";
import { RoundButton, UnreadDot } from "./parts";
import { useT } from "@/i18n/I18nProvider";

export interface InboxPaneProps {
  folder: InboxFolder;
  onFolder: (folder: InboxFolder) => void;
  items: InboxItem[];
  loading: boolean;
  error: boolean;
  hasMore: boolean;
  requestsUnread: boolean;
  query: string;
  onQuery: (q: string) => void;
  unreadOnly: boolean;
  onUnreadOnly: (on: boolean) => void;
  selectedId: string | null;
  onRetry: () => void;
  onLoadMore: () => void;
  onCompose: () => void;
  /** Primary has no conversation: only the title and the empty state show. */
  bare: boolean;
}

export function MessagesHeader({ onCompose }: { onCompose: () => void }) {
  const t = useT();
  return (
    <header
      data-messages-bar=""
      className={clsx(
        "flex h-11 shrink-0 items-center justify-between px-5 md:gap-3 md:px-4",
        MESSAGES_FRAME.bar,
      )}
    >
      <span className="w-20 md:hidden" />
      <h1 className="font-display text-[17px] font-bold leading-[22px] text-text md:min-w-0 md:flex-1 md:truncate md:text-title-lg md:font-semibold md:leading-[30px]">
        {t("Messages")}
      </h1>
      <span className="flex w-20 justify-end md:w-auto md:-me-1.5">
        <RoundButton label={t("New message")} onClick={onCompose}>
          <SquarePen size={20} aria-hidden />
        </RoundButton>
      </span>
    </header>
  );
}

/**
 * One state block (empty, error, no matches, the "Your messages" prompt).
 * From 880 the inbox and the pane beside it can each show one, side by side
 * in areas that share their top and bottom (MessagesHome): every block is the
 * same height there and starts at its top, so the icons and titles of the
 * two sit on one line whatever their copy or actions.
 */
export function StateBlock({
  icon,
  title,
  body,
  action,
  tone = "accent",
  role,
  heading = "p",
}: {
  icon: React.ReactNode;
  title: string;
  body: string;
  action?: React.ReactNode;
  tone?: "accent" | "error";
  role?: "alert";
  heading?: "p" | "h2";
}) {
  const Title = heading;
  return (
    <div
      role={role}
      data-messages-state=""
      className="flex flex-1 flex-col items-center justify-center px-4"
    >
      <div
        data-messages-block=""
        className="flex w-full max-w-[361px] flex-col items-center gap-3 px-6 py-8 text-center min-[880px]:min-h-[320px] min-[880px]:justify-start"
      >
        <span
          className={clsx(
            "grid size-16 place-items-center rounded-pill",
            tone === "error"
              ? "bg-raised text-error"
              : "bg-accent-tint text-accent",
          )}
        >
          {icon}
        </span>
        <Title className="font-display text-[18px] font-medium leading-[22px] text-text">
          {title}
        </Title>
        <p className="max-w-[280px] text-body text-text-2">{body}</p>
        {action}
      </div>
    </div>
  );
}

export function InboxPane({
  folder,
  onFolder,
  items,
  loading,
  error,
  hasMore,
  requestsUnread,
  query,
  onQuery,
  unreadOnly,
  onUnreadOnly,
  selectedId,
  onRetry,
  onLoadMore,
  onCompose,
  bare,
}: InboxPaneProps) {
  const t = useT();
  const router = useRouter();
  const needle = query.trim().toLowerCase();
  const shown = items.filter(
    (i) =>
      (!unreadOnly || i.unread > 0) &&
      (!needle ||
        i.title.toLowerCase().includes(needle) ||
        (i.last_message?.preview ?? "").toLowerCase().includes(needle)),
  );
  const filtering = needle !== "" || unreadOnly;
  const emptyFolder = !loading && !error && items.length === 0;

  return (
    <section
      aria-label={t("Conversations")}
      data-testid="inbox-pane"
      className={clsx(
        "flex min-h-0 flex-1 flex-col pt-6",
        MESSAGES_FRAME.paneTop,
      )}
    >
      <MessagesHeader onCompose={onCompose} />
      {bare ? (
        <StateBlock
          icon={<Send size={28} aria-hidden />}
          title={t("No messages yet")}
          body={t(
            "Start a conversation with a designer, or reply when a shop writes to you.",
          )}
          action={
            <Button
              kind="tonal"
              size="sm"
              className="h-11 w-40 rounded-card"
              onClick={() => router.push("/dashboard/explore")}
            >
              {t("Find People")}
            </Button>
          }
        />
      ) : (
        <>
          <div className="flex shrink-0 flex-col gap-3 px-4 py-2">
            <div className="flex h-11 items-center gap-2 rounded-card bg-raised ps-3 pe-1 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent">
              <Search size={20} aria-hidden className="shrink-0 text-text-2" />
              <input
                type="text"
                role="searchbox"
                value={query}
                onChange={(e) => onQuery(e.target.value)}
                placeholder={
                  unreadOnly ? t("Search unread messages") : t("Search")
                }
                aria-label={t("Search messages")}
                autoComplete="off"
                enterKeyHint="search"
                className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
              />
              {query.length > 0 ? (
                <SearchClearButton onClear={() => onQuery("")} />
              ) : null}
              <Pressable
                type="button"
                aria-label={t("Show unread only")}
                aria-pressed={unreadOnly}
                onClick={() => onUnreadOnly(!unreadOnly)}
                className={clsx(
                  "grid size-11 shrink-0 place-items-center rounded-pill",
                  "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                  unreadOnly
                    ? "bg-accent-tint text-accent-text"
                    : "text-text hover:bg-hover active:bg-pressed",
                )}
              >
                <SlidersHorizontal size={20} aria-hidden />
              </Pressable>
            </div>
            <div
              role="tablist"
              aria-label={t("Folder")}
              className="flex h-11 items-center"
            >
              {(["primary", "requests"] as const).map((f) => (
                <span key={f} className="flex h-11 items-center px-1">
                  <Pressable
                    type="button"
                    role="tab"
                    aria-selected={folder === f}
                    onClick={() => onFolder(f)}
                    className={clsx(
                      "flex h-9 items-center gap-1.5 rounded-pill px-3.5 text-micro font-semibold",
                      "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                      folder === f
                        ? "bg-accent-tint text-text"
                        : "text-text-2 hover:bg-hover active:bg-pressed",
                    )}
                  >
                    {f === "primary" ? t("Primary") : t("Requests")}
                    {f === "requests" && requestsUnread && folder !== f ? (
                      <UnreadDot className="size-1.5" />
                    ) : null}
                  </Pressable>
                </span>
              ))}
            </div>
          </div>
          <div
            data-inbox-body=""
            className="flex min-h-0 flex-1 flex-col overflow-y-auto"
          >
            {loading ? (
              <div
                role="status"
                aria-label={t("Loading messages")}
                className="flex flex-col"
              >
                {Array.from({ length: 8 }, (_, i) => (
                  <ConversationRowSkeleton key={i} />
                ))}
              </div>
            ) : error ? (
              <StateBlock
                role="alert"
                tone="error"
                icon={<CircleAlert size={24} aria-hidden />}
                title={
                  folder === "requests"
                    ? t("Couldn’t load your requests")
                    : t("Couldn’t load your inbox")
                }
                body={t("Check your connection and try again.")}
                action={
                  <Button size="sm" className="mt-1" onClick={onRetry}>
                    {t("Try Again")}
                  </Button>
                }
              />
            ) : emptyFolder && folder === "primary" ? (
              <StateBlock
                icon={<Send size={28} aria-hidden />}
                title={t("No messages yet")}
                body={t(
                  "Start a conversation with a designer, or reply when a shop writes to you.",
                )}
              />
            ) : emptyFolder ? (
              <StateBlock
                icon={<Mail size={24} aria-hidden />}
                title={t("No requests")}
                body={t(
                  "Messages from people you do not follow will show up here.",
                )}
              />
            ) : (
              <>
                {folder === "requests" ? (
                  <div className="px-4 py-1">
                    <div className="flex items-center gap-3 border-b border-border px-4 py-2.5">
                      <Bell
                        size={24}
                        aria-hidden
                        className="shrink-0 text-accent"
                      />
                      <div className="flex min-w-0 flex-col gap-0.5">
                        <p className="text-body font-semibold text-text">
                          {t("Keep payments in Apparule")}
                        </p>
                        <p className="text-micro text-text-2">
                          {t(
                            "Pay designers here so your money stays protected.",
                          )}
                        </p>
                      </div>
                    </div>
                  </div>
                ) : null}
                {shown.length === 0 && filtering ? (
                  <StateBlock
                    icon={<Search size={24} aria-hidden />}
                    title={t("No conversations match")}
                    body={t("Check the spelling or try another name.")}
                  />
                ) : (
                  <ul className="flex flex-col">
                    {shown.map((item) => (
                      <li key={`${item.kind}-${item.id}`}>
                        <ConversationRow
                          item={item}
                          selected={item.id === selectedId}
                          request={folder === "requests"}
                        />
                      </li>
                    ))}
                  </ul>
                )}
                {hasMore ? (
                  <div className="flex justify-center p-3">
                    <Button kind="tonal" size="sm" onClick={onLoadMore}>
                      {t("Show More")}
                    </Button>
                  </div>
                ) : null}
              </>
            )}
          </div>
        </>
      )}
    </section>
  );
}

/**
 * Right pane when no chat is open (DM1 "Your messages"). `topInset` moves the
 * top of its state area down to the top of the inbox's body beside it (under
 * its search and folder tabs), whatever the inbox shows, so the prompt never
 * moves when only the inbox changed and lines up with a state shown there.
 */
export function NoChatSelected({
  onNew,
  topInset = 0,
}: {
  onNew: () => void;
  topInset?: number;
}) {
  const t = useT();
  return (
    <div
      data-testid="no-chat-selected"
      className="flex min-h-0 flex-1 flex-col"
      style={topInset > 0 ? { paddingTop: topInset } : undefined}
    >
      <StateBlock
        heading="h2"
        icon={<MessagesSquare size={28} aria-hidden />}
        title={t("Your messages")}
        body={t("Pick a conversation or start a new one.")}
        action={
          <Button
            kind="tonal"
            size="sm"
            className="h-11 rounded-card px-5"
            onClick={onNew}
          >
            {t("New Message")}
          </Button>
        }
      />
    </div>
  );
}
