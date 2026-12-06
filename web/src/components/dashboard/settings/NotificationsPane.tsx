"use client";

// Notifications (B7): per-event switches, optimistic with rollback (MI-18).
// Payment receipts and delivery confirmations are always sent.
import { useRouter } from "next/navigation";
import {
  Calendar,
  Heart,
  Megaphone,
  MessageSquare,
  Radio,
  Send,
  Users,
  type LucideIcon,
} from "lucide-react";
import type { NotificationPrefs } from "@/models";
import { Switch } from "@/components/ui/Switch";
import { useToasts } from "../toast-context";
import { ListSkeleton, PaneError, PaneHeader } from "./PaneParts";
import { SectionHead, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";

const GROUPS: {
  title: string;
  rows: { key: keyof NotificationPrefs; title: string; icon: LucideIcon }[];
}[] = [
  {
    title: "Activity",
    rows: [
      { key: "likes", title: "Likes", icon: Heart },
      { key: "comments", title: "Comments", icon: MessageSquare },
      { key: "new_followers", title: "New Followers", icon: Users },
      { key: "messages", title: "Messages", icon: Send },
    ],
  },
  {
    title: "Live and Events",
    rows: [
      { key: "live_started", title: "Live Started", icon: Radio },
      { key: "event_reminders", title: "Event Reminders", icon: Calendar },
    ],
  },
  {
    title: "Offers",
    rows: [{ key: "ads_and_offers", title: "Ads and Offers", icon: Megaphone }],
  },
];

export function NotificationsPane() {
  const { account, loading, error, reload, setPref } = useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();

  return (
    <section
      aria-label="Notifications"
      className="flex min-w-0 flex-1 flex-col"
      data-testid="notifications-pane"
    >
      <PaneHeader
        title="Notifications"
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {loading ? (
        <ListSkeleton />
      ) : error || !account ? (
        <PaneError
          title="Couldn't load notification settings"
          onRetry={() => void reload()}
        />
      ) : (
        <div className="flex flex-col">
          {GROUPS.map((group) => (
            <div key={group.title} role="group" aria-label={group.title}>
              <SectionHead>{group.title}</SectionHead>
              {group.rows.map(({ key, title, icon }) => (
                <SettingsRow
                  key={key}
                  icon={icon}
                  title={title}
                  trailing={
                    <Switch
                      aria-label={title}
                      checked={account.notification_prefs[key]}
                      onCheckedChange={(checked) =>
                        setPref(key, checked).catch(() =>
                          showToast({
                            kind: "error",
                            message: "Couldn't save the preference",
                          }),
                        )
                      }
                    />
                  }
                />
              ))}
            </div>
          ))}
          <p className="px-4 pt-4 text-caption text-text-2">
            Payment receipts and delivery confirmations are always sent.
          </p>
        </div>
      )}
    </section>
  );
}
