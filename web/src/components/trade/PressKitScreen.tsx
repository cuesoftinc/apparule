"use client";

// A designer's or an event's press kit (the phone app's Press Kit): the
// biography, the approved pictures and the contacts. Its owner edits it and
// decides whether it shows; a reader sees the contacts only as verified press.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useRouter } from "next/navigation";
import { Download, UserRound } from "@/components/icons";
import { KitForm } from "@/components/dashboard/settings/PressKitPane";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { useKitDownloads } from "@/controllers/use-kit-downloads";
import { useRoles } from "@/controllers/use-roles";
import { usePressKit, type PressKitTarget } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { PressKit } from "@/models/entities/trade";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";
import { ErrorState } from "@/components/ui/ErrorState";

type Picture = PressKit["images"][number];

function Gallery({
  title,
  empty,
  pictures,
  testId,
  downloads,
  downloadable,
}: {
  title: string;
  empty: string;
  pictures: Picture[];
  testId: string;
  downloads: ReturnType<typeof useKitDownloads>;
  downloadable: boolean;
}) {
  const t = useT();
  return (
    <section className="flex flex-col gap-3" data-testid={testId}>
      <h2 className="font-sans text-body font-semibold text-text">{title}</h2>
      {pictures.length === 0 ? (
        <p className="text-body text-text-2">{empty}</p>
      ) : (
        <ul className={`${PICTURE_GRID} grid-cols-3 md:grid-cols-4`}>
          {pictures.map((image) => (
            <li key={image.id} className="flex flex-col gap-2">
              <GridTile src={image.url ?? ""} alt={image.caption} />
              {downloadable ? (
                <Button
                  kind="secondary"
                  size="sm"
                  aria-label={t("Download {name}", {
                    name: image.caption || t("pressKitImage"),
                  })}
                  loading={downloads.busy === image.id}
                  onClick={() => void downloads.one(image.id)}
                >
                  {t("Download")}
                </Button>
              ) : null}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

/** Press accounts that staff have not verified yet are told why nothing downloads. */
function DownloadsHint() {
  const t = useT();
  const roles = useRoles();
  if (!roles.isPress) return null;
  return (
    <p className="text-micro text-text-2" data-testid="kit-downloads-locked">
      {t("Downloads open once staff verify your press account")}
    </p>
  );
}

function KitReader({ kit }: { kit: PressKit }) {
  const t = useT();
  const downloads = useKitDownloads(kit.id);
  const lookbook = kit.lookbook ?? [];
  const downloadable = kit.downloadable === true;
  const contact = kit.contact;
  return (
    <div
      className="flex flex-col gap-4 px-page pb-6 pt-2"
      data-testid="kit-reader"
    >
      <p className="whitespace-pre-line text-body text-text">{kit.bio}</p>
      {downloads.failed ? (
        <Banner tone="warn">{t("Couldn’t download — try again.")}</Banner>
      ) : null}
      {downloadable && kit.images.length + lookbook.length > 0 ? (
        <div>
          <Button
            kind="secondary"
            loading={downloads.busy === "all"}
            onClick={() => void downloads.all()}
          >
            <Download size={16} aria-hidden />
            {t("Download All")}
          </Button>
        </div>
      ) : kit.images.length + lookbook.length > 0 ? (
        <DownloadsHint />
      ) : null}
      <Gallery
        title={t("pressKitImages")}
        empty={t("pressKitImagesEmpty")}
        pictures={kit.images}
        testId="kit-images"
        downloads={downloads}
        downloadable={downloadable}
      />
      {lookbook.length > 0 ? (
        <Gallery
          title={t("Lookbook")}
          empty={t("No lookbook pages yet")}
          pictures={lookbook}
          testId="kit-lookbook"
          downloads={downloads}
          downloadable={downloadable}
        />
      ) : null}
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
      <PageHeader
        title={t("pressKitTitle")}
        back={{ onBack: () => router.back() }}
      />
      {state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : state.status === "denied" ? (
        <p className="px-page pt-2 text-body text-text-2">
          {t("pressKitEmpty")}
        </p>
      ) : kit.kit === null ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={kit.reload}
        />
      ) : kit.kit.can_edit ? (
        <KitForm initial={kit.kit} kit={kit} />
      ) : (
        <KitReader kit={kit.kit} />
      )}
    </section>
  );
}
