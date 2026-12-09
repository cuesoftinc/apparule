"use client";

// Share This Outfit (C80): the paper plane sends the look inside the app
// first, like Instagram: a people picker with the look's designer pinned first
// (a Send button per row posts the look as a card in the chat), then Copy Link,
// Copy Link + My Measurements, Report Post and More (the system share sheet,
// else the link) for outside apps. One sheet card width (--sheet-card-w).
import clsx from "clsx";
import { Search } from "lucide-react";
import { useMemo, useState } from "react";
import type { Post, Recipient } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { Button } from "@/components/ui/Button";
import { MenuItem } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";
import { SearchClearButton } from "@/components/ui/SearchClearButton";
import { useRecipients } from "@/controllers/use-recipients";
import { copyText } from "@/lib/copy-text";
import { messagesRepo } from "@/models/repositories/messages-repo";
import {
  latestMeasurements,
  vaultRepo,
} from "@/models/repositories/vault-repo";
import { Face } from "../messages/parts";
import { ReportDialog } from "../safety/ReportDialog";
import { useToasts } from "../toast-context";
import { measurementsShareText } from "../vault/measurements-share";

type SendState = "sending" | "sent" | "failed";

/** The designer first, then the people you follow, each person once. */
export function pinDesigner(post: Post, people: Recipient[]): Recipient[] {
  const designer: Recipient = {
    account: {
      id: post.designer.id,
      username: post.designer.username,
      display_name: post.designer.display_name,
      avatar_url: post.designer.avatar_url,
      is_designer: true,
      verified: post.designer.verified,
    },
    ...(post.designer.city ? { city: post.designer.city } : {}),
  };
  return [designer, ...people.filter((r) => r.account.id !== post.designer.id)];
}

export interface ShareSheetProps {
  post: Post | null;
  onOpenChange: (open: boolean) => void;
  /** MI-9: the view flashes the card's border once the link is copied. */
  onCopied?: (postId: string) => void;
}

export function ShareSheet({ post, onOpenChange, onCopied }: ShareSheetProps) {
  const { account } = useAuth();
  const { showToast } = useToasts();
  const [query, setQuery] = useState("");
  const [sent, setSent] = useState<Record<string, SendState>>({});
  const [report, setReport] = useState<Post | null>(null);
  const people = useRecipients(query, post !== null);
  const searching = query.trim() !== "";

  const rows = useMemo(() => {
    if (!post) return [];
    return searching ? people.items : pinDesigner(post, people.items);
  }, [post, people.items, searching]);

  const close = (open: boolean) => {
    onOpenChange(open);
    if (!open) {
      setQuery("");
      setSent({});
    }
  };

  const send = async (to: Recipient) => {
    if (!post) return;
    const id = to.account.id;
    setSent((s) => ({ ...s, [id]: "sending" }));
    try {
      await messagesRepo.create({
        members: [id],
        message: {
          kind: "shared_post",
          shared_ref: { type: "post", id: post.id },
        },
      });
      setSent((s) => ({ ...s, [id]: "sent" }));
    } catch {
      setSent((s) => ({ ...s, [id]: "failed" }));
    }
  };

  const link = post ? `${window.location.origin}/p/${post.id}` : "";

  const copy = async (withMeasurements: boolean) => {
    if (!post) return;
    let text = link;
    if (withMeasurements) {
      try {
        const page = await vaultRepo.sessions();
        const latest = latestMeasurements(page.items);
        if (latest.length > 0)
          text = `${text}\n\n${measurementsShareText(latest)}`;
      } catch {
        // vault unavailable: share the link alone
      }
    }
    try {
      await copyText(text);
    } catch {
      // clipboard unavailable
    }
    showToast({
      kind: "neutral",
      message: withMeasurements ? "Link + measurements copied" : "Link copied",
    });
    onCopied?.(post.id);
    close(false);
  };

  const more = async () => {
    if (typeof navigator.share === "function") {
      try {
        await navigator.share({ url: link });
      } catch {
        // dismissed
      }
      close(false);
      return;
    }
    await copy(false);
  };

  const canReport =
    post !== null && post.designer.username !== account?.username;

  return (
    <>
      <Sheet
        open={post !== null}
        onOpenChange={close}
        title="Share This Outfit"
      >
        {post ? (
          <div data-testid="share-sheet" className="flex flex-col gap-3">
            <div className="flex h-11 items-center gap-2 rounded-card bg-raised pl-3 pr-1 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent">
              <Search size={20} aria-hidden className="shrink-0 text-text-2" />
              <input
                type="text"
                role="searchbox"
                aria-label="Search people"
                placeholder="Search people"
                autoComplete="off"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
              />
              {query.length > 0 ? (
                <SearchClearButton onClear={() => setQuery("")} />
              ) : null}
            </div>
            <ul
              aria-label="Send to"
              data-testid="share-people"
              className="flex max-h-[232px] flex-col overflow-y-auto"
            >
              {people.loading && rows.length === 0 ? (
                <li role="status" className="px-1 py-3 text-body text-text-2">
                  Loading people…
                </li>
              ) : rows.length === 0 ? (
                <li className="px-1 py-3 text-body text-text-2">
                  No accounts match
                </li>
              ) : (
                rows.map((r) => {
                  const state = sent[r.account.id];
                  return (
                    <li
                      key={r.account.id}
                      data-testid="share-person"
                      className="flex h-14 items-center gap-3 px-1"
                    >
                      <Face
                        src={r.account.avatar_url}
                        name={r.account.display_name}
                        size={40}
                      />
                      <span className="flex min-w-0 flex-1 flex-col">
                        <span className="truncate text-body font-semibold text-text">
                          {r.account.display_name}
                        </span>
                        <span className="truncate text-micro text-text-2">
                          {r.account.id === post.designer.id
                            ? "Designer"
                            : `@${r.account.username}`}
                        </span>
                      </span>
                      <Button
                        kind={state === "sent" ? "quiet" : "tonal"}
                        size="sm"
                        disabled={state === "sending" || state === "sent"}
                        aria-label={`Send to ${r.account.display_name}`}
                        onClick={() => void send(r)}
                        className={clsx(state === "failed" && "text-error")}
                      >
                        {state === "sent"
                          ? "Sent"
                          : state === "failed"
                            ? "Try Again"
                            : "Send"}
                      </Button>
                    </li>
                  );
                })
              )}
            </ul>
            <div role="menu" aria-label="Share outside the app">
              <MenuItem
                label="Copy Link"
                testId="share-link-only"
                onSelect={() => void copy(false)}
              />
              <MenuItem
                label="Copy Link + My Measurements"
                testId="share-link-with-measurements"
                onSelect={() => void copy(true)}
              />
              {canReport ? (
                <MenuItem
                  label="Report Post"
                  destructive
                  onSelect={() => {
                    setReport(post);
                    close(false);
                  }}
                />
              ) : null}
              <MenuItem label="More" onSelect={() => void more()} />
            </div>
          </div>
        ) : null}
      </Sheet>
      {report ? (
        <ReportDialog
          open
          onOpenChange={(open) => {
            if (!open) setReport(null);
          }}
          subject={{ kind: "post", id: report.id }}
          blockTarget={{
            username: report.designer.username,
            name: report.designer.display_name,
            location: report.designer.city,
            avatarUrl: report.designer.avatar_url,
          }}
        />
      ) : null}
    </>
  );
}
