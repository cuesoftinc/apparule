"use client";

// Blocked Accounts (Privacy and Consent): everyone the viewer blocked,
// newest first, each with Unblock; loading rows, an empty line and an error
// with Try Again. No Figma frame draws it: it takes the Settings row style.
import { useState } from "react";
import { useBlockedAccounts } from "@/controllers/use-moderation";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { useToasts } from "../toast-context";
import { ListSkeleton } from "./PaneParts";
import { GroupTitle } from "./SettingsRow";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

export function BlockedAccountsSection() {
  const t = useT();
  const { accounts, loading, error, reload, unblock } = useBlockedAccounts();
  const { showToast } = useToasts();
  const [working, setWorking] = useState<string | null>(null);

  const onUnblock = async (username: string) => {
    if (working) return;
    setWorking(username);
    try {
      await unblock(username);
      showToast({
        message: tNow("You unblocked @{username}", { username: username }),
      });
    } catch {
      showToast({
        kind: "error",
        message: tNow("Couldn’t unblock @{username}. Try again.", {
          username: username,
        }),
      });
    } finally {
      setWorking(null);
    }
  };

  return (
    <section aria-labelledby="blocked-accounts" data-testid="blocked-accounts">
      <GroupTitle>
        <span id="blocked-accounts">{t("Blocked Accounts")}</span>
      </GroupTitle>
      {loading ? (
        <ListSkeleton rows={3} />
      ) : error ? (
        <ErrorState
          fill
          title={t("Couldn’t load blocked accounts")}
          onRetry={() => void reload()}
        />
      ) : accounts.length === 0 ? (
        <p className="px-page py-2 text-body text-text-2">
          {t(
            "When you block someone from their profile, a post or a chat, they show here. They are not told.",
          )}
        </p>
      ) : (
        <ul className="flex flex-col">
          {accounts.map(({ account }) => (
            <li
              key={account.id}
              className="flex min-h-[60px] items-center gap-3 px-page py-2"
            >
              <Avatar
                size={44}
                src={account.avatar_url}
                name={account.display_name}
              />
              <span className="flex min-w-0 flex-1 flex-col">
                <span className="truncate text-body font-semibold text-text">
                  {account.display_name}
                </span>
                <span className="truncate text-caption text-text-2">
                  @{account.username}
                </span>
              </span>
              <Button
                kind="secondary"
                size="sm"
                loading={working === account.username}
                disabled={working !== null && working !== account.username}
                aria-label={t("Unblock @{username}", {
                  username: account.username,
                })}
                onClick={() => void onUnblock(account.username)}
              >
                {t("Unblock")}
              </Button>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
