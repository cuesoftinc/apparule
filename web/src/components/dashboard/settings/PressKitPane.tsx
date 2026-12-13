"use client";

// A designer's press kit: biography, contacts for verified press, whether
// visitors see it, and the approved pictures.
import { FileInput } from "@/components/ui/Input";
import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { ImagePlus, X } from "@/components/icons";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";
import { Pressable } from "@/components/ui/Pressable";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { useAuth } from "@/auth/AuthContext";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { SafetyStartingLine } from "@/components/ui/SafetyStartingLine";
import { Switch } from "@/components/ui/Switch";
import { usePressKit } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { PressKit } from "@/models/entities/trade";
import { EmptyState } from "@/components/ui/EmptyState";
import { PaneHeader, RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { TextLine } from "./TradeParts";
import { ErrorState } from "@/components/ui/ErrorState";

export type KitState = ReturnType<typeof usePressKit>;

/** The kit's pictures as tiles, each with its own Remove; a tile holds the place of one being added. */
function PictureList({
  pictures,
  empty,
  uploading,
  fallback,
  onRemove,
  testId,
}: {
  pictures: PressKit["images"];
  empty: string;
  uploading: boolean;
  fallback: string;
  onRemove: (id: string) => void;
  testId: string;
}) {
  const t = useT();
  if (pictures.length === 0 && !uploading) {
    return <p className="px-page text-body text-text-2">{empty}</p>;
  }
  return (
    <ul
      data-testid={testId}
      className={`${PICTURE_GRID} grid-cols-3 px-page md:grid-cols-4`}
    >
      {pictures.map((picture) => (
        <li key={picture.id} className="relative">
          <GridTile src={picture.url ?? ""} alt={picture.caption || fallback} />
          <Pressable
            type="button"
            aria-label={`${t("Remove")}: ${picture.caption || fallback}`}
            onClick={() => onRemove(picture.id)}
            className="absolute end-1 top-1 grid size-7 cursor-pointer place-items-center rounded-pill bg-media-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/70 active:bg-scrim motion-reduce:transition-none"
          >
            <X size={16} aria-hidden />
          </Pressable>
        </li>
      ))}
      {uploading ? (
        <li aria-busy="true" data-testid="kit-picture-uploading">
          <SkeletonBlock className="aspect-[129.667/172] w-full rounded-none" />
          <span className="sr-only">{t("Uploading…")}</span>
        </li>
      ) : null}
    </ul>
  );
}

export function KitForm({
  initial,
  kit,
}: {
  initial: PressKit;
  kit: KitState;
}) {
  const t = useT();
  const files = useRef<HTMLInputElement>(null);
  const [bio, setBio] = useState(initial.bio);
  const [name, setName] = useState(initial.contact?.name ?? "");
  const [email, setEmail] = useState(initial.contact?.email ?? "");
  const [phone, setPhone] = useState(initial.contact?.phone ?? "");
  const [published, setPublished] = useState(initial.published);
  const [imageFailed, setImageFailed] = useState(false);
  const [uploading, setUploading] = useState<"photo" | "lookbook" | null>(null);
  const images = kit.kit?.images ?? initial.images;
  const pages = kit.kit?.lookbook ?? initial.lookbook ?? [];
  const lookbookFiles = useRef<HTMLInputElement>(null);
  const [pageFailed, setPageFailed] = useState(false);
  const draft = (isPublished = published) => ({
    bio: bio.trim(),
    contact_name: name.trim(),
    contact_email: email.trim(),
    contact_phone: phone.trim(),
    published: isPublished,
  });
  // The switch is saved as it is flipped; a refused save puts it back.
  const publish = async (on: boolean) => {
    setPublished(on);
    if (!(await kit.save(draft(on)))) setPublished(!on);
  };
  const addPicture = async (file: File, kind: "photo" | "lookbook") => {
    setUploading(kind);
    const ok = await kit.addImage(file, "", kind, draft());
    setUploading(null);
    return ok;
  };
  return (
    <div className="flex flex-col pb-6">
      <p className="px-page pt-2 text-body text-text-2">
        {t("pressKitSettingsMeta")}
      </p>
      {kit.failure ? (
        <div className="px-page pt-2">
          <Banner tone="warn">{t("pressKitSaveFailed")}</Banner>
        </div>
      ) : null}
      <SettingsRow
        icon={ImagePlus}
        title={t("pressKitPublished")}
        subtitle={t("pressKitPublishedMeta")}
        wrapSubtitle
        trailing={
          <Switch
            aria-label={t("pressKitPublished")}
            checked={published}
            onCheckedChange={(on) => void publish(on)}
          />
        }
      />
      <div className="flex flex-col gap-3 px-page pt-3">
        <TextLine
          label={t("pressKitBio")}
          value={bio}
          onChange={setBio}
          maxLength={2000}
          multiline
        />
        <TextLine
          label={t("pressKitContactName")}
          value={name}
          onChange={setName}
          maxLength={120}
        />
        <TextLine
          label={t("pressKitContactEmail")}
          value={email}
          onChange={setEmail}
          type="email"
        />
        <TextLine
          label={t("pressKitContactPhone")}
          value={phone}
          onChange={setPhone}
          type="tel"
        />
        <Button loading={kit.busy} onClick={() => void kit.save(draft())}>
          {t("pressSave")}
        </Button>
      </div>
      <GroupTitle>{t("pressKitImages")}</GroupTitle>
      {imageFailed ? (
        <div className="px-page pb-2">
          <Banner tone="warn">{t("webKitImageFailed")}</Banner>
        </div>
      ) : null}
      <PictureList
        pictures={images}
        empty={t("pressKitImagesEmpty")}
        uploading={uploading === "photo"}
        fallback={t("pressKitImage")}
        onRemove={(id) => void kit.removeImage(id)}
        testId="kit-image-list"
      />
      <FileInput
        ref={files}
        accept="image/*"
        hidden
        data-testid="kit-image-input"
        onChange={async (e) => {
          const file = e.target.files?.[0];
          e.target.value = "";
          if (!file) return;
          setImageFailed(!(await addPicture(file, "photo")));
        }}
      />
      <div className="px-page pt-3">
        <Button
          kind="secondary"
          loading={uploading === "photo"}
          onClick={() => files.current?.click()}
        >
          {t("webKitAddImage")}
        </Button>
      </div>
      {kit.safetyStarting ? (
        <SafetyStartingLine className="px-page pt-2 text-caption text-text-2" />
      ) : null}
      <GroupTitle>{t("Lookbook")}</GroupTitle>
      {pageFailed ? (
        <div className="px-4 pb-2">
          <Banner tone="warn">{t("webKitImageFailed")}</Banner>
        </div>
      ) : null}
      <PictureList
        pictures={pages}
        empty={t("No lookbook pages yet")}
        uploading={uploading === "lookbook"}
        fallback={t("Lookbook page")}
        onRemove={(id) => void kit.removeImage(id)}
        testId="kit-lookbook-list"
      />
      <FileInput
        ref={lookbookFiles}
        accept="image/*"
        hidden
        data-testid="kit-lookbook-input"
        onChange={async (e) => {
          const file = e.target.files?.[0];
          e.target.value = "";
          if (!file) return;
          setPageFailed(!(await addPicture(file, "lookbook")));
        }}
      />
      <div className="px-4 pt-3">
        <Button
          kind="secondary"
          loading={uploading === "lookbook"}
          onClick={() => lookbookFiles.current?.click()}
        >
          {t("Add Lookbook Page")}
        </Button>
      </div>
    </div>
  );
}

function DesignerPressKit() {
  const t = useT();
  const router = useRouter();
  const kit = usePressKit();
  return (
    <section
      aria-label={t("pressKitTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="press-kit-pane"
    >
      <PaneHeader
        title={t("pressKitTitle")}
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {kit.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : kit.kit === null ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={kit.reload}
        />
      ) : (
        <KitForm initial={kit.kit} kit={kit} />
      )}
    </section>
  );
}

/** A press kit belongs to a designer; a shopper reads where it starts. */
export function PressKitPane() {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  if (account?.designer.enabled === true) return <DesignerPressKit />;
  return (
    <section
      aria-label={t("pressKitTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="press-kit-pane"
    >
      <PaneHeader
        title={t("pressKitTitle")}
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      <EmptyState
        context="notice"
        role="status"
        icon={ImagePlus}
        className="flex-1 justify-center"
        line={t(
          "Press kits are for designer profiles. Become a designer to publish one.",
        )}
        ctaLabel={t("Become a Designer")}
        onCta={() => router.push("/dashboard/settings/designer")}
      />
    </section>
  );
}
