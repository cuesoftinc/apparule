"use client";

// MI-7: unfollow always goes through a confirm sheet (prevents accidental).
import { Avatar } from "@/components/ui/Avatar";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";
import { useT } from "@/i18n/I18nProvider";

export interface UnfollowTarget {
  username: string;
  unfollow: () => Promise<void>;
}

export function UnfollowConfirmSheet({
  target,
  onOpenChange,
}: {
  target: UnfollowTarget | null;
  onOpenChange: (open: boolean) => void;
}) {
  const t = useT();
  if (!target) return null;
  return (
    <ConfirmDialog
      open
      onOpenChange={onOpenChange}
      title={t("Unfollow?")}
      lead={
        <div className="flex justify-center">
          <Avatar size={56} name={target.username} />
        </div>
      }
      body={t("Their new outfits will stop showing in your feed.")}
      confirmLabel={`${t("Unfollow @")}${target.username}`}
      destructive
      onConfirm={() => {
        void target.unfollow();
        onOpenChange(false);
      }}
    />
  );
}
