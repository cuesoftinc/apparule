"use client";

// A designer's press kit: biography, contacts for verified press, whether
// visitors see it, and the approved pictures.
import { FileInput } from "@/components/ui/Input";
import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { ImagePlus, X } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { SafetyStartingLine } from "@/components/ui/SafetyStartingLine";
import { Switch } from "@/components/ui/Switch";
import { usePressKit } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { PressKit } from "@/models/entities/trade";
import {
  DesignerOnlyState,
  PaneError,
  PaneHeader,
  RowsSkeleton,
} from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { TextLine } from "./TradeParts";

export type KitState = ReturnType<typeof usePressKit>;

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
  const images = kit.kit?.images ?? initial.images;
  const pages = kit.kit?.lookbook ?? initial.lookbook ?? [];
  const lookbookFiles = useRef<HTMLInputElement>(null);
  const [pageFailed, setPageFailed] = useState(false);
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
            onCheckedChange={setPublished}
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
        <Button
          loading={kit.busy}
          onClick={() =>
            void kit.save({
              bio: bio.trim(),
              contact_name: name.trim(),
              contact_email: email.trim(),
              contact_phone: phone.trim(),
              published,
            })
          }
        >
          {t("pressSave")}
        </Button>
      </div>
      <GroupTitle>{t("pressKitImages")}</GroupTitle>
      {imageFailed ? (
        <div className="px-page pb-2">
          <Banner tone="warn">{t("webKitImageFailed")}</Banner>
        </div>
      ) : null}
      {images.length === 0 ? (
        <p className="px-page text-body text-text-2">
          {t("pressKitImagesEmpty")}
        </p>
      ) : (
        images.map((image) => (
          <SettingsRow
            key={image.id}
            icon={X}
            title={image.caption || t("pressKitImage")}
            subtitle={t("pressKitRemoveImage")}
            chevron={false}
            onClick={() => void kit.removeImage(image.id)}
          />
        ))
      )}
      <FileInput
        ref={files}
        accept="image/*"
        hidden
        data-testid="kit-image-input"
        onChange={async (e) => {
          const file = e.target.files?.[0];
          e.target.value = "";
          if (!file) return;
          setImageFailed(!(await kit.addImage(file, "")));
        }}
      />
      <div className="px-page pt-3">
        <Button
          kind="secondary"
          loading={kit.busy}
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
      {pages.length === 0 ? (
        <p className="px-4 text-body text-text-2">
          {t("No lookbook pages yet")}
        </p>
      ) : (
        pages.map((page) => (
          <SettingsRow
            key={page.id}
            icon={X}
            title={page.caption || t("Lookbook page")}
            subtitle={t("pressKitRemoveImage")}
            chevron={false}
            onClick={() => void kit.removeImage(page.id)}
          />
        ))
      )}
      <FileInput
        ref={lookbookFiles}
        accept="image/*"
        hidden
        data-testid="kit-lookbook-input"
        onChange={async (e) => {
          const file = e.target.files?.[0];
          e.target.value = "";
          if (!file) return;
          setPageFailed(!(await kit.addImage(file, "", "lookbook")));
        }}
      />
      <div className="px-4 pt-3">
        <Button
          kind="secondary"
          loading={kit.busy}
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
        <PaneError title={t("pressLoadFailedTitle")} onRetry={kit.reload} />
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
      <DesignerOnlyState
        icon={ImagePlus}
        line={t(
          "Press kits are for designer profiles. Become a designer to publish one.",
        )}
        onBecome={() => router.push("/dashboard/settings/designer")}
      />
    </section>
  );
}
