"use client";

// Chat pane — pages.md DM3 (thread, request, group chat) with DM7 beside it as
// the Group Info panel. States: Loading skeleton, "Say hello" empty, the
// "Couldn’t load new messages" banner over saved messages, "Couldn’t load this
// chat" when nothing was saved, a locked composer once you are out of a group
// or cannot message the account, the Request bar for a request sent to you,
// and "Waiting for them to accept" after you wrote first.
import clsx from "clsx";
import { useLayoutEffect, useRef, useState } from "react";
import { ChevronLeft, Lock } from "@/components/icons";
import { EmptyState } from "@/components/ui/EmptyState";
import { useRouter } from "next/navigation";
import type { ReportSubjectKind } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { INBOX_REFRESH_EVENT } from "@/controllers/use-inbox";
import { Composer } from "@/components/ui/Composer";
import { ErrorState } from "@/components/ui/ErrorState";
import { PagedFooter } from "@/components/ui/PagedFooter";
import {
  useConversation,
  type ChatEntry,
  type SendResult,
} from "@/controllers/use-conversation";
import { BlockDialog, type BlockTarget } from "../safety/BlockDialog";
import { ReportDialog } from "../safety/ReportDialog";
import {
  isMessagingRestricted,
  MessagingRestrictedBanner,
} from "../safety/MessagingRestricted";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { useToasts } from "../toast-context";
import { ChatBubble, DateDivider, TypingBubble } from "./ChatBubble";
import { ChatHeader } from "./ChatHeader";
import {
  ChatBubblesSkeleton,
  ChatIntro,
  ChatSkeleton,
  StaleBanner,
} from "./ChatStates";
import { GroupInfoPanel } from "./GroupInfoPanel";
import { MessageActionsDialog } from "./MessageActionsDialog";
import { MESSAGES_FRAME } from "./messages-frame";
import { PeopleDialog } from "./PeopleDialog";
import { RoundButton, dayKey, dayLabel } from "./parts";
import { RequestBar } from "./RequestBar";
import { copyText } from "@/lib/copy-text";
import { slowDownMessage } from "@/lib/slow-down";
import { hideConversation } from "@/lib/hidden-conversations";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";
import { siteUrl } from "@/lib/site";

/** One message's row inside the thread's scroll box. */
function rowOf(list: HTMLElement, id: string): HTMLElement | null {
  return list.querySelector<HTMLElement>(
    `[id=${JSON.stringify(`message-${id}`)}]`,
  );
}

export function ChatPane({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const viewerId = account?.id ?? null;
  const chat = useConversation(id, viewerId, (error) => {
    const message = slowDownMessage(error, "messages");
    if (message) showToast({ kind: "error", message });
  });
  const [infoOpen, setInfoOpen] = useState(false);
  const [addOpen, setAddOpen] = useState(false);
  const [working, setWorking] = useState(false);
  const [replyTarget, setReplyTarget] = useState<ChatEntry | null>(null);
  const [actions, setActions] = useState<{
    entry: ChatEntry;
    anchor: DOMRect;
  } | null>(null);
  const [report, setReport] = useState<{
    kind: ReportSubjectKind;
    id: string;
    blocks?: BlockTarget;
  } | null>(null);
  const [blockOpen, setBlockOpen] = useState(false);
  const listRef = useRef<HTMLDivElement | null>(null);

  const { conversation, entries } = chat;
  const listLength = entries.length;
  const typing = chat.typing;
  // The thread follows its newest message; older messages that load above
  // keep the row that was on top where it was.
  const keepTop = useRef<{ id: string; top: number } | null>(null);
  const firstId = entries[0]?.message.id ?? null;
  const earlierLoading = chat.earlier === "loading";
  useLayoutEffect(() => {
    const el = listRef.current;
    if (!el) return;
    const held = keepTop.current;
    if (held) {
      const node = rowOf(el, held.id);
      if (node && firstId !== held.id) {
        el.scrollTop += node.getBoundingClientRect().top - held.top;
        keepTop.current = null;
      } else if (!earlierLoading) {
        keepTop.current = null;
      }
      return;
    }
    el.scrollTop = el.scrollHeight;
  }, [listLength, typing, chat.loading, infoOpen, firstId, earlierLoading]);
  const loadEarlier = () => {
    const first = entries[0];
    const node =
      first && listRef.current
        ? rowOf(listRef.current, first.message.id)
        : null;
    keepTop.current =
      first && node
        ? { id: first.message.id, top: node.getBoundingClientRect().top }
        : null;
    return chat.loadEarlier();
  };

  const back = () => router.push("/dashboard/messages");
  const toast = (message: string, kind: "neutral" | "error" = "neutral") =>
    showToast({ kind, message });

  const active =
    conversation?.members.filter((m) => m.state === "active") ?? [];
  const others = active.filter((m) => m.account.id !== viewerId);
  const isGroup = conversation?.kind === "group";
  const other = others[0]?.account;
  const people = others.map((m) => m.account);
  const requestFrom = conversation?.request?.from;
  const title = isGroup
    ? (conversation?.title ??
      others.map((m) => m.account.display_name).join(", "))
    : (requestFrom?.display_name ?? other?.display_name ?? tNow("Message"));
  const status = requestFrom
    ? tNow("Message request")
    : conversation?.request_sent
      ? tNow("Request sent")
      : isGroup
        ? tNow("{count} members", { count: active.length })
        : tNow("Active now");
  const locked = conversation?.locked === true;
  const lockedReason = !locked
    ? undefined
    : isGroup
      ? tNow("You’re no longer in this group")
      : tNow("You can’t message this account");
  const hasOwn = entries.some((e) => e.mine && !e.message.deleted);
  const waiting = conversation?.request_sent === true && hasOwn;

  const afterSend = (result: Promise<SendResult>) =>
    void result.then((r) => {
      if (r === "request_pending") toast("Waiting for them to accept");
    });

  const runAnswer = async (task: () => Promise<void>, done: () => void) => {
    setWorking(true);
    try {
      await task();
      done();
    } catch {
      toast("Couldn’t do that. Try again.", "error");
    } finally {
      setWorking(false);
    }
  };

  // Staff restricted this account: the composer is replaced, reading stays.
  const restrictedUntil = isMessagingRestricted(
    account?.messaging_restricted_until,
  )
    ? account!.messaging_restricted_until!
    : null;
  const askForReview = async () => {
    try {
      await moderationRepo.askRestrictionReview();
      toast(tNow("We will take another look and tell you what we decide."));
    } catch {
      toast(tNow("Couldn’t send the request. Try again."), "error");
    }
  };

  // A request is declined; a direct chat the API keeps leaves this inbox.
  const deleteConversation = () => {
    if (requestFrom) {
      void runAnswer(chat.decline, () => {
        toast("Request declined");
        back();
      });
      return;
    }
    hideConversation(id);
    window.dispatchEvent(new Event(INBOX_REFRESH_EVENT));
    back();
  };

  const copy = async (entry: ChatEntry) => {
    const text =
      entry.message.body ??
      (entry.message.shared_ref
        ? `${siteUrl()}/p/${entry.message.shared_ref.id}`
        : "");
    try {
      await copyText(text);
    } catch {
      // clipboard unavailable: the toast still confirms the action
    }
    toast("Copied");
  };

  const blockTarget: BlockTarget | undefined = other
    ? {
        username: other.username,
        name: other.display_name,
        avatarUrl: other.avatar_url,
      }
    : undefined;

  const replyOf = (entry: ChatEntry) =>
    entry.message.reply_to_id
      ? entries.find((e) => e.message.id === entry.message.reply_to_id)?.message
      : undefined;

  const jumpTo = (messageId: string) => {
    const target = listRef.current?.querySelector<HTMLElement>(
      `[id=${JSON.stringify(`message-${messageId}`)}]`,
    );
    if (!target) return;
    target.scrollIntoView({
      block: "center",
      behavior: window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches
        ? "auto"
        : "smooth",
    });
    target.animate?.(
      [{ backgroundColor: "var(--color-hover, rgba(0,0,0,0.06))" }, {}],
      { duration: 900 },
    );
  };

  const header = (
    <ChatHeader
      title={title}
      status={status}
      people={people}
      group={isGroup}
      profileHref={other ? `/dashboard/${other.username}` : undefined}
      onBack={back}
      onInfo={() => setInfoOpen(true)}
      onReport={() =>
        setReport({ kind: "conversation", id, blocks: blockTarget })
      }
      onBlock={() => setBlockOpen(true)}
      onDelete={deleteConversation}
    />
  );

  let body: React.ReactNode;
  if (chat.loading) {
    body = (
      <>
        {/* the way back stays while the thread loads; the rest is skeleton */}
        <header className="flex h-14 shrink-0 items-center gap-1 border-b border-border ps-1 pe-2 min-[880px]:gap-2 min-[880px]:ps-4">
          <RoundButton
            label={t("Back")}
            className={MESSAGES_FRAME.backToInbox}
            onClick={back}
          >
            <ChevronLeft size={24} aria-hidden />
          </RoundButton>
          <span
            aria-hidden="true"
            data-skeleton=""
            className="flex items-center gap-3"
          >
            <span className="size-8 rounded-pill bg-border" />
            <span className="flex flex-col gap-1.5">
              <span className="h-2.5 w-24 rounded-pill bg-border" />
              <span className="h-2 w-16 rounded-pill bg-border" />
            </span>
          </span>
        </header>
        <ChatSkeleton />
        <Composer
          className="[&>*]:max-w-none"
          onSend={() => undefined}
          lockedReason={t("Message")}
        />
      </>
    );
  } else if (chat.failed || !conversation) {
    body = (
      <>
        {/* the bar holds only the way back, so it goes where the arrow goes */}
        <header
          className={clsx(
            "flex h-14 shrink-0 items-center border-b border-border ps-1",
            MESSAGES_FRAME.backToInbox,
          )}
        >
          <RoundButton label={t("Back")} onClick={back}>
            <ChevronLeft size={24} aria-hidden />
          </RoundButton>
        </header>
        <div
          data-messages-state=""
          className="flex flex-1 items-center justify-center"
        >
          {chat.gone ? (
            <EmptyState
              context="profile"
              icon={Lock}
              title={t("This chat isn’t available")}
              line={t("It may have been removed, or it is not open to you.")}
              ctaLabel={t("Back to Messages")}
              onCta={back}
            />
          ) : (
            <ErrorState
              title={t("Couldn’t load this chat")}
              onRetry={() => void chat.reload()}
            />
          )}
        </div>
      </>
    );
  } else {
    body = (
      <>
        {header}
        {chat.stale ? <StaleBanner onRetry={() => void chat.reload()} /> : null}
        {entries.length === 0 && !typing && !requestFrom ? (
          <ChatIntro
            name={title}
            handle={other ? `@${other.username}` : ""}
            src={other?.avatar_url}
            profileHref={
              !isGroup && other ? `/dashboard/${other.username}` : undefined
            }
          />
        ) : (
          <div
            ref={listRef}
            role="log"
            aria-label={t("Messages")}
            aria-live="polite"
            className={clsx(
              "flex min-h-0 flex-1 flex-col overflow-y-auto pb-bar-inset",
              conversation.request_sent && "justify-end",
            )}
          >
            <PagedFooter
              edge="start"
              hasMore={chat.hasEarlier}
              loading={earlierLoading}
              failed={chat.earlier === "failed"}
              onLoadMore={() => void loadEarlier()}
              count={listLength}
              skeleton={<ChatBubblesSkeleton />}
              testId="chat-earlier"
            />
            {entries.map((entry, index) => {
              const day = dayKey(new Date(entry.message.created_at));
              const previous = entries[index - 1];
              const divider =
                !previous ||
                dayKey(new Date(previous.message.created_at)) !== day;
              return (
                <div
                  key={entry.message.id}
                  id={`message-${entry.message.id}`}
                  className="flex flex-col"
                >
                  {divider ? (
                    <DateDivider label={dayLabel(entry.message.created_at)} />
                  ) : null}
                  <ChatBubble
                    entry={entry}
                    replyTo={replyOf(entry)}
                    onJumpTo={jumpTo}
                    reaction={chat.reactions[entry.message.id]}
                    onActions={(e, anchor) => setActions({ entry: e, anchor })}
                    onReply={locked ? undefined : (e) => setReplyTarget(e)}
                    onRetry={(key) => afterSend(chat.retry(key))}
                  />
                </div>
              );
            })}
            {typing && !locked ? (
              <TypingBubble
                src={other?.avatar_url}
                name={other?.display_name ?? title}
              />
            ) : null}
            {waiting ? (
              <div className="flex justify-center px-page py-2">
                <span
                  data-testid="waiting-pill"
                  className="rounded-pill bg-raised px-3 py-1 text-micro text-text-2"
                >
                  {t("Waiting for them to accept")}
                </span>
              </div>
            ) : null}
          </div>
        )}
        {requestFrom ? (
          <RequestBar
            from={requestFrom}
            working={working}
            onAccept={() =>
              void runAnswer(chat.accept, () => toast("Request accepted"))
            }
            onDecline={() =>
              void runAnswer(chat.decline, () => {
                toast("Request declined");
                back();
              })
            }
          />
        ) : restrictedUntil ? (
          <div className="flex flex-col gap-3 px-page pb-3">
            <MessagingRestrictedBanner
              until={restrictedUntil}
              onAskForReview={() => void askForReview()}
            />
            <Composer
              data-testid="restricted-composer"
              label={t("Messaging is restricted")}
              lockedReason={t("Messaging is restricted")}
              onSend={() => undefined}
            />
          </div>
        ) : (
          <Composer
            key={id}
            placement="absolute"
            className="[&>*]:max-w-none"
            lockedReason={lockedReason}
            replyingTo={
              replyTarget
                ? {
                    name: replyTarget.mine
                      ? "yourself"
                      : (replyTarget.message.sender?.display_name ?? title),
                    preview:
                      replyTarget.message.body ??
                      (replyTarget.message.kind === "image" ? "Photo" : ""),
                  }
                : null
            }
            onCancelReply={() => setReplyTarget(null)}
            onTyping={chat.notifyTyping}
            onPhotoRejected={(reason) => toast(reason, "error")}
            onSend={(text, photos) => {
              afterSend(chat.send(text, replyTarget?.message.id, photos));
              setReplyTarget(null);
            }}
          />
        )}
      </>
    );
  }

  return (
    <div
      className="flex min-h-0 flex-1"
      data-testid="chat-pane"
      data-conversation={id}
    >
      <section
        aria-label={t("Conversation")}
        className={clsx(
          "relative flex min-w-0 flex-1 flex-col pt-2",
          MESSAGES_FRAME.paneTop,
          infoOpen && "hidden xl:flex",
        )}
      >
        {body}
      </section>
      {infoOpen ? (
        <aside
          aria-label={t("Group")}
          className="flex min-w-0 flex-1 flex-col border-border xl:w-[360px] xl:flex-none xl:border-s"
        >
          <GroupInfoPanel
            conversation={conversation}
            loading={chat.loading}
            failed={chat.failed}
            viewerId={viewerId}
            onBack={() => setInfoOpen(false)}
            onRetry={() => void chat.reload()}
            onAdd={() => setAddOpen(true)}
            onMute={(m) =>
              void chat
                .setMuted(m)
                .catch(() => toast("Couldn’t change that. Try again.", "error"))
            }
            onLeave={() =>
              void runAnswer(
                () => chat.removeMember(viewerId ?? ""),
                () => toast("You left the group"),
              )
            }
            onRemove={(accountId) =>
              void runAnswer(
                () => chat.removeMember(accountId),
                () => toast("Removed from the group"),
              )
            }
            onReport={() => setReport({ kind: "conversation", id })}
          />
        </aside>
      ) : null}
      <MessageActionsDialog
        target={actions}
        reaction={
          actions ? chat.reactions[actions.entry.message.id] : undefined
        }
        onClose={() => setActions(null)}
        onReply={(e) => setReplyTarget(e)}
        onCopy={(e) => void copy(e)}
        onDelete={(e) =>
          void chat
            .removeMessage(e.message.id)
            .catch(() =>
              toast("Couldn’t delete the message. Try again.", "error"),
            )
        }
        onReact={(e, emoji) => chat.react(e.message.id, emoji)}
        onReport={(e) =>
          setReport({
            kind: "message",
            id: e.message.id,
            blocks: e.message.sender
              ? {
                  username: e.message.sender.username,
                  name: e.message.sender.display_name,
                  avatarUrl: e.message.sender.avatar_url,
                }
              : undefined,
          })
        }
      />
      {report ? (
        <ReportDialog
          open
          onOpenChange={(o) => !o && setReport(null)}
          subject={{ kind: report.kind, id: report.id }}
          blockTarget={report.blocks}
          // A blocked direct chat disappears for the blocker, as after Block;
          // a group survives a block (flows/trust-safety.md §3).
          onBlocked={() =>
            isGroup ? void chat.reload() : router.replace("/dashboard/messages")
          }
        />
      ) : null}
      {blockTarget ? (
        <BlockDialog
          open={blockOpen}
          onOpenChange={setBlockOpen}
          target={blockTarget}
          from={{ kind: "conversation", id }}
          onBlocked={() => router.replace("/dashboard/messages")}
        />
      ) : null}
      <PeopleDialog
        open={addOpen}
        onOpenChange={setAddOpen}
        mode="add"
        groupId={id}
        current={active.map((m) => m.account.id)}
        onCreated={() => {
          toast("People added");
          void chat.reload();
        }}
      />
    </div>
  );
}
