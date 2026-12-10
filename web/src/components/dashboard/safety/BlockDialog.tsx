"use client";

// Block Confirm as a centred web dialog (Figma Web 12): who they are, what
// blocking does, Block and Cancel; "Blocking…" while it works and an error
// row with Try Again. Blocks are silent (data-model.md §6.2).
import { useState } from "react";
import { useBlock } from "@/controllers/use-moderation";
import { Avatar } from "@/components/ui/Avatar";
import { useOptionalToasts } from "../toast-context";
import { DialogAction } from "../vault/DialogAction";
import { VaultDialog } from "../vault/VaultDialog";
import { BannerRow } from "./BannerRow";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export interface BlockTarget {
  username: string;
  name: string;
  location?: string | null;
  avatarUrl?: string | null;
}

export interface BlockDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  target: BlockTarget;
  /** The content the block is made from; the staff signal names it. */
  from?: { kind: string; id: string } | null;
  /**
   * Called once the account is blocked, before the dialog closes: a page that
   * is the blocked person's leaves. Every listing screen has already reloaded
   * through the post-block step, and the "You blocked @x" toast shows.
   */
  onBlocked?: (target: BlockTarget) => void;
}

export function BlockDialog({
  open,
  onOpenChange,
  target,
  from,
  onBlocked,
}: BlockDialogProps) {
  const t = useT();
  const { working, block } = useBlock();
  const toasts = useOptionalToasts();
  const [failed, setFailed] = useState(false);

  const change = (next: boolean) => {
    if (!next) setFailed(false);
    onOpenChange(next);
  };

  const submit = async () => {
    if (working) return;
    setFailed(false);
    try {
      await block(
        target.username,
        from ?? { kind: "account", id: target.username },
      );
      toasts?.showToast({
        message: tNow("You blocked @{username}", { username: target.username }),
      });
      onBlocked?.(target);
      change(false);
    } catch {
      setFailed(true);
    }
  };

  const handle = [`@${target.username}`, target.location]
    .filter(Boolean)
    .join(" · ");

  return (
    <VaultDialog
      open={open}
      onOpenChange={change}
      title={t("Block {name}?", { name: target.name })}
      size="report"
      testId="block-dialog"
    >
      <div className="px-4 pb-2">
        {failed ? (
          <BannerRow
            tone="error"
            title={t("Couldn’t block this account")}
            className="mb-3.5"
          >
            {t("Check your connection and try again.")}
          </BannerRow>
        ) : null}
        <div className="flex items-center gap-3 pb-[15px] pt-[5px]">
          <Avatar
            size={44}
            src={target.avatarUrl}
            name={target.name}
            className="shrink-0"
          />
          <div className="flex min-w-0 flex-col">
            <p className="truncate text-body font-semibold text-text">
              {target.name}
            </p>
            <p className="truncate text-micro text-text-2">{handle}</p>
          </div>
        </div>
        <p className="pb-3.5 text-body leading-[21px] text-text-2">
          {t(
            "They will not be able to message you, see your stories or find your profile. They will not be told that you blocked them.",
          )}
        </p>
        <DialogAction
          kind="danger"
          size="xl"
          className="w-full"
          disabled={working}
          onClick={() => void submit()}
        >
          {working ? (
            t("Blocking…")
          ) : failed ? (
            t("Try Again")
          ) : (
            <>
              {t("Block")} {target.name}
            </>
          )}
        </DialogAction>
        <DialogAction
          kind="secondary"
          size="xl"
          className="mt-3.5 w-full"
          onClick={() => change(false)}
        >
          {t("Cancel")}
        </DialogAction>
      </div>
    </VaultDialog>
  );
}
