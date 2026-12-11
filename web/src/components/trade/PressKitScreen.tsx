"use client";

// A designer's or an event's press kit (the phone app's Press Kit): the
// biography, the approved pictures and the contacts. Its owner edits it and
// decides whether it shows; a reader sees the contacts only as verified press.
import { useRouter } from "next/navigation";
import { UserRound } from "@/components/icons";
import { KitForm } from "@/components/dashboard/settings/PressKitPane";
import {
  PaneError,
  PaneHeader,
  RowsSkeleton,
} from "@/components/dashboard/settings/PaneParts";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { usePressKit, type PressKitTarget } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { PressKit } from "@/models/entities/trade";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";

function KitReader({ kit }: { kit: PressKit }) {
  const t = useT();
  const contact = kit.contact;
  return (
    <div
      className="flex flex-col gap-4 px-page pb-6 pt-2"
      data-testid="kit-reader"
    >
      <p className="whitespace-pre-line text-body text-text">{kit.bio}</p>
      <h2 className="font-sans text-body font-semibold text-text">
        {t("pressKitImages")}
      </h2>
      {kit.images.length === 0 ? (
        <p className="text-body text-text-2">{t("pressKitImagesEmpty")}</p>
      ) : (
        <ul className={`${PICTURE_GRID} grid-cols-3 md:grid-cols-4`}>
          {kit.images.map((image) => (
            <li key={image.id}>
              <GridTile src={image.url ?? ""} alt={image.caption} />
            </li>
          ))}
        </ul>
      )}
      {contact ? (
        <div className="flex flex-col" data-testid="kit-contact">
          <SettingsRow
            icon={UserRound}
            title={contact.name}
            subtitle={[contact.email, contact.phone]
              .filter(Boolean)
              .join(" · ")}
            chevron={false}
          />
        </div>
      ) : kit.contact_held ? (
        <p className="text-micro text-text-2">{t("pressKitContactHeld")}</p>
      ) : null}
    </div>
  );
}

export function PressKitScreen({ target }: { target: PressKitTarget }) {
  const t = useT();
  const router = useRouter();
  const kit = usePressKit(target);
  const state = kit.state;
  return (
    <section
      aria-label={t("pressKitTitle")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="press-kit-screen"
    >
      <PaneHeader
        title={t("pressKitTitle")}
        onBack={() => router.back()}
        headingLevel={1}
      />
      {state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : state.status === "denied" ? (
        <p className="px-page pt-2 text-body text-text-2">
          {t("pressKitEmpty")}
        </p>
      ) : kit.kit === null ? (
        <PaneError title={t("pressLoadFailedTitle")} onRetry={kit.reload} />
      ) : kit.kit.can_edit ? (
        <KitForm initial={kit.kit} kit={kit} />
      ) : (
        <KitReader kit={kit.kit} />
      )}
    </section>
  );
}
