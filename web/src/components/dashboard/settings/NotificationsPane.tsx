"use client";

// Notifications (B7): per-event switches, optimistic with rollback (MI-18).
// Payment receipts and delivery confirmations are always sent.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useRouter } from "next/navigation";
import {
  Calendar,
  Heart,
  Megaphone,
  MessageSquare,
  Radio,
  Send,
  Users,
  type IconComponent,
} from "@/components/icons";
import type { NotificationPrefs } from "@/models";
import { Switch } from "@/components/ui/Switch";
import { useToasts } from "../toast-context";
import { RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

const GROUPS: {
  title: string;
  rows: { key: keyof NotificationPrefs; title: string; icon: IconComponent }[];
}[] = [
  {
    title: N_("Activity"),
    rows: [
      { key: "likes", title: N_("Likes"), icon: Heart },
      { key: "comments", title: N_("Comments"), icon: MessageSquare },
      { key: "new_followers", title: N_("New Followers"), icon: Users },
      { key: "messages", title: N_("Messages"), icon: Send },
    ],
  },
  {
    title: N_("Live and Events"),
    rows: [
      { key: "live_started", title: N_("Live Started"), icon: Radio },
      { key: "event_reminders", title: N_("Event Reminders"), icon: Calendar },
    ],
  },
  {
    title: N_("Offers"),
    rows: [
      { key: "ads_and_offers", title: N_("Ads and Offers"), icon: Megaphone },
    ],
  },
];

export function NotificationsPane() {
  const t = useT();
  const { account, loading, error, reload, setPref } = useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();

  return (
    <section
      aria-label={t("Notifications")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="notifications-pane"
    >
      <PageHeader
        title={t("Notifications")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {loading ? (
        <RowsSkeleton sections={[4, 2, 1]} trailing="switch" detail={false} />
      ) : error || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load notification settings")}
          onRetry={() => void reload()}
        />
      ) : (
        <div className="flex flex-col">
          {GROUPS.map((group) => (
            <div key={group.title} role="group" aria-label={group.title}>
              <GroupTitle>{group.title}</GroupTitle>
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
                            message: N_("Couldn't save the preference"),
                          }),
                        )
                      }
                    />
                  }
                />
              ))}
            </div>
          ))}
        </div>
      )}
    </section>
  );
}
