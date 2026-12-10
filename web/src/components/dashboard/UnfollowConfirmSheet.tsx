"use client";

// MI-7: unfollow always goes through a confirm sheet (prevents accidental).
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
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
    <Sheet open onOpenChange={onOpenChange} title={t("Unfollow?")}>
      <div className="flex flex-col items-center gap-4 py-2 text-center">
        <Avatar size={56} name={target.username} />
        <p className="text-body text-text-2">
          {t("Their new outfits will stop showing in your feed.")}
        </p>
        <div className="flex w-full flex-col gap-2">
          <ButtonGroup fill>
            <Button
              kind="destructive"
              onClick={() => {
                void target.unfollow();
                onOpenChange(false);
              }}
            >
              {t("Unfollow @")}
              {target.username}
            </Button>
            <Button kind="secondary" onClick={() => onOpenChange(false)}>
              {t("Cancel")}
            </Button>
          </ButtonGroup>
        </div>
      </div>
    </Sheet>
  );
}
