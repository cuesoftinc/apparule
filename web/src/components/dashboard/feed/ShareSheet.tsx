"use client";

// Send To (C80; Figma Web "Send To" frames 1204:361002 to 1204:361495): the
// paper plane opens an in-app people picker: a search field with the
// designers-only filter, the look's designer pinned first under Designer,
// then People You Follow, a check on each picked row and a chip per pick.
// With nobody picked, Share Link and Share Link + My Measurements stand under
// a divider for outside apps; with picks, a Note field and a full-width Send
// take their place and the look goes to each person as a card in the chat.
import { IconButton } from "@/components/ui/IconButton";
import { BareInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { uuid } from "@/lib/uuid";
import clsx from "clsx";
import {
  Check,
  Link2,
  Ruler,
  Search,
  SlidersHorizontal,
} from "@/components/icons";
import { useMemo, useState } from "react";
import type { Post, Recipient } from "@/models";
import { Button } from "@/components/ui/Button";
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
import { PersonChip } from "../messages/PeopleDialog";
import { useToasts } from "../toast-context";
import { measurementsShareText } from "../vault/measurements-share";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

type SendStatus = "idle" | "sending" | "failed";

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

function subtitle(r: Recipient, designer: boolean): string {
  const lead = designer ? tNow("Designer") : `@${r.account.username}`;
  return r.city ? `${lead} · ${r.city}` : lead;
}

const SECTION = "flex h-12 items-center px-1 text-body font-semibold text-text";
const ROW_LINK =
  "flex h-12 w-full cursor-pointer items-center gap-3 rounded-card px-1 text-start text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none";

export interface ShareSheetProps {
  post: Post | null;
  onOpenChange: (open: boolean) => void;
  /** MI-9: the view flashes the card's border once the link is copied. */
  onCopied?: (postId: string) => void;
}

export function ShareSheet({ post, onOpenChange, onCopied }: ShareSheetProps) {
  const t = useT();
  const { showToast } = useToasts();
  const [query, setQuery] = useState("");
  const [designersOnly, setDesignersOnly] = useState(false);
  const [picked, setPicked] = useState<Recipient[]>([]);
  const [note, setNote] = useState("");
  const [status, setStatus] = useState<SendStatus>("idle");
  const people = useRecipients(query, post !== null);
  const searching = query.trim() !== "";

  const rows = useMemo(() => {
    if (!post) return [];
    const list = searching ? people.items : pinDesigner(post, people.items);
    return designersOnly ? list.filter((r) => r.account.is_designer) : list;
  }, [post, people.items, searching, designersOnly]);

  const close = (open: boolean) => {
    onOpenChange(open);
    if (!open) {
      setQuery("");
      setDesignersOnly(false);
      setPicked([]);
      setNote("");
      setStatus("idle");
    }
  };

  const toggle = (r: Recipient) =>
    setPicked((prev) =>
      prev.some((p) => p.account.id === r.account.id)
        ? prev.filter((p) => p.account.id !== r.account.id)
        : [...prev, r],
    );

  const send = async () => {
    if (!post || picked.length === 0 || status === "sending") return;
    setStatus("sending");
    const failed: Recipient[] = [];
    for (const to of picked) {
      try {
        const conversation = await messagesRepo.create({
          members: [to.account.id],
          message: {
            kind: "shared_post",
            shared_ref: { type: "post", id: post.id },
          },
        });
        if (note.trim()) {
          await messagesRepo.send(
            conversation.id,
            { kind: "text", body: note.trim() },
            uuid(),
          );
        }
      } catch {
        failed.push(to);
      }
    }
    if (failed.length === 0) {
      showToast({ kind: "neutral", message: N_("Sent") });
      close(false);
      return;
    }
    setPicked(failed);
    setStatus("failed");
  };

  const link = post ? `${window.location.origin}/p/${post.id}` : "";

  const copy = async (withMeasurements: boolean) => {
    if (!post) return;
    let text = link;
    let measured = false;
    if (withMeasurements) {
      try {
        const page = await vaultRepo.sessions();
        const latest = latestMeasurements(page.items);
        if (latest.length > 0) {
          text = `${text}\n\n${measurementsShareText(latest)}`;
          measured = true;
        }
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
      message: !withMeasurements
        ? tNow("Link copied")
        : measured
          ? tNow("Link + measurements copied")
          : tNow("Link copied. You have no measurements yet"),
    });
    onCopied?.(post.id);
    close(false);
  };

  const pinned = rows.filter(
    (r) => !searching && post !== null && r.account.id === post.designer.id,
  );
  const others = rows.filter((r) => !pinned.includes(r));

  const row = (r: Recipient) => {
    const on = picked.some((p) => p.account.id === r.account.id);
    const isDesigner = post !== null && r.account.id === post.designer.id;
    return (
      <li key={r.account.id} data-testid="share-person">
        <Pressable
          type="button"
          aria-pressed={on}
          aria-label={t("Send to {displayName}", {
            displayName: r.account.display_name,
          })}
          onClick={() => toggle(r)}
          className={clsx(
            "flex h-16 w-full cursor-pointer items-center gap-3 rounded-card px-1 text-start transition-colors duration-120 ease-standard focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none",
            on ? "bg-accent-tint" : "hover:bg-hover active:bg-pressed",
          )}
        >
          <Face
            src={r.account.avatar_url}
            name={r.account.display_name}
            size={44}
          />
          <span className="flex min-w-0 flex-1 flex-col gap-0.5">
            <span className="truncate font-display text-body font-bold text-text">
              {r.account.display_name}
            </span>
            <span className="truncate text-micro text-text-2">
              {subtitle(r, isDesigner || r.account.is_designer === true)}
            </span>
          </span>
          {on ? (
            <Check size={20} aria-hidden className="shrink-0 text-accent" />
          ) : null}
        </Pressable>
      </li>
    );
  };

  return (
    <Sheet open={post !== null} onOpenChange={close} title={t("Send To")}>
      {post ? (
        <div data-testid="share-sheet" className="flex flex-col">
          <div className="flex h-11 items-center gap-2 rounded-card bg-raised ps-3 pe-1 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent">
            <Search size={20} aria-hidden className="shrink-0 text-text-2" />
            <BareInput
              type="text"
              role="searchbox"
              aria-label={t("Search people")}
              placeholder={t("Search people")}
              autoComplete="off"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
            />
            {query.length > 0 ? (
              <SearchClearButton onClear={() => setQuery("")} />
            ) : null}
            <IconButton
              size="md"
              type="button"
              aria-label={t("Show designers only")}
              aria-pressed={designersOnly}
              onClick={() => setDesignersOnly((v) => !v)}
              tone={designersOnly ? "tint" : "default"}
              className="shrink-0"
            >
              <SlidersHorizontal size={20} aria-hidden />
            </IconButton>
          </div>
          {picked.length > 0 ? (
            <div className="flex flex-wrap gap-2 pt-3">
              {picked.map((p) => (
                <PersonChip
                  key={p.account.id}
                  person={p}
                  onRemove={() => toggle(p)}
                />
              ))}
            </div>
          ) : null}
          <div
            data-testid="share-people"
            className="max-h-[300px] overflow-y-auto"
          >
            {people.loading && rows.length === 0 ? (
              <p role="status" className="px-1 py-3 text-body text-text-2">
                {t("Loading people…")}
              </p>
            ) : rows.length === 0 ? (
              <p className="px-1 py-3 text-body text-text-2">
                {t("No accounts match")}
              </p>
            ) : (
              <>
                {pinned.length > 0 ? (
                  <>
                    <p className={SECTION}>{t("Designer")}</p>
                    <ul aria-label={t("Designer")}>{pinned.map(row)}</ul>
                  </>
                ) : null}
                {others.length > 0 ? (
                  <>
                    <p className={SECTION}>
                      {searching ? t("Results") : t("People You Follow")}
                    </p>
                    <ul aria-label={t("People")}>{others.map(row)}</ul>
                  </>
                ) : null}
              </>
            )}
          </div>
          {picked.length === 0 ? (
            <div
              role="menu"
              aria-label={t("Share outside the app")}
              className="mt-1 border-t border-border pt-1"
            >
              <Pressable
                type="button"
                role="menuitem"
                data-testid="share-link-only"
                onClick={() => void copy(false)}
                className={ROW_LINK}
              >
                <Link2 size={20} aria-hidden />

                {t("Share Link")}
              </Pressable>
              <Pressable
                type="button"
                role="menuitem"
                data-testid="share-link-with-measurements"
                onClick={() => void copy(true)}
                className={ROW_LINK}
              >
                <Ruler size={20} aria-hidden />

                {t("Share Link + My Measurements")}
              </Pressable>
            </div>
          ) : (
            <div className="mt-1 flex flex-col gap-3 border-t border-border pt-3">
              <div className="flex flex-col gap-1">
                <label
                  htmlFor="share-note"
                  className="text-micro font-semibold text-text"
                >
                  {t("Note")}
                </label>
                <BareInput
                  id="share-note"
                  type="text"
                  value={note}
                  maxLength={200}
                  placeholder={t("Add a note")}
                  onChange={(e) => setNote(e.target.value)}
                  className="h-9 w-full border-b border-border bg-transparent text-body text-text outline-none placeholder:text-text-2 focus:border-accent"
                />
              </div>
              {status === "failed" ? (
                <p role="alert" className="text-caption text-error">
                  {t("Couldn’t send to everyone. Try again.")}
                </p>
              ) : null}
              <Button
                disabled={status === "sending"}
                onClick={() => void send()}
                className="w-full"
              >
                {status === "sending" ? t("Sending…") : t("Send")}
              </Button>
            </div>
          )}
        </div>
      ) : null}
    </Sheet>
  );
}
