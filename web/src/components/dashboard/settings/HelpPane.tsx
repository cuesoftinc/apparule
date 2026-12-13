"use client";

// Help and Support (H-001): the public support page's contact lines and links
// as a settings pane, so the signed-in app keeps its shell and its way back.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useRouter } from "next/navigation";
import {
  CircleHelp,
  FileText,
  Flag,
  Lock,
  Mail,
  Phone,
  Shield,
  Trash2,
  type IconComponent,
} from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";
import {
  DELETE_ACCOUNT_SCREEN,
  SUPPORT_EMAIL,
  SUPPORT_PHONES,
  SUPPORT_PHONE_REGIONS,
  telHref,
} from "@/lib/support";
import { SUPPORT_PAGE } from "@/components/landing/public-pages-content";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";

const LINK_ICON: Record<string, IconComponent> = {
  "Help Centre": CircleHelp,
  "Delete Your Account": Trash2,
  "Child Safety": Shield,
  "Report a Post or a Message": Flag,
  "Privacy Notice": Lock,
  "Terms of Use": FileText,
};

/** A region's English name from the browser's own data, else its code. */
function regionName(code: string): string {
  try {
    return new Intl.DisplayNames(["en"], { type: "region" }).of(code) ?? code;
  } catch {
    return code;
  }
}

export function HelpPane() {
  const t = useT();
  const router = useRouter();
  return (
    <section
      aria-label={t("Help and Support")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="help-pane"
    >
      <PageHeader
        title={t("Help and Support")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      <div className="flex flex-col pb-6">
        <p className="px-page pt-2 text-body text-text-2">
          {t(SUPPORT_PAGE.header.subtitle)}
        </p>
        <GroupTitle>{t("Contact")}</GroupTitle>
        <SettingsRow
          icon={Mail}
          title={t(SUPPORT_PAGE.email.title)}
          subtitle={SUPPORT_EMAIL}
          wrapSubtitle
          href={`mailto:${SUPPORT_EMAIL}`}
          external
        />
        {SUPPORT_PHONES.map((phone) => (
          <SettingsRow
            key={phone}
            icon={Phone}
            title={t(SUPPORT_PAGE.phone.title)}
            subtitle={`${phone} · ${regionName(SUPPORT_PHONE_REGIONS[phone])}`}
            wrapSubtitle
            href={telHref(phone)}
            external
          />
        ))}
        <GroupTitle>{t(SUPPORT_PAGE.more.title)}</GroupTitle>
        {SUPPORT_PAGE.more.links.map((link) => {
          const href = "href" in link ? link.href : undefined;
          const inApp = href === "/delete-account";
          return (
            <SettingsRow
              key={link.title}
              icon={LINK_ICON[link.title]}
              title={t(link.title)}
              subtitle={t(link.body)}
              wrapSubtitle
              href={inApp ? DELETE_ACCOUNT_SCREEN : href}
              external={Boolean(href) && !inApp}
              chevron={Boolean(href)}
            />
          );
        })}
      </div>
    </section>
  );
}
