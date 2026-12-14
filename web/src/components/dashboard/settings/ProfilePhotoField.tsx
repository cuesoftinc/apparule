"use client";

// The profile photo on Edit Profile: a large centred avatar with a Change
// Photo action. The action opens a sheet (Choose from Library, Take Photo on
// touch devices, Remove Photo when a photo is set); a chosen file goes to the
// square crop, then up with a progress line, with Retry when it fails.
import { Avatar } from "@/components/ui/Avatar";
import { AvatarCropper } from "@/components/ui/AvatarCropper";
import { Button } from "@/components/ui/Button";
import { FileInput } from "@/components/ui/Input";
import { MenuItem } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { useAvatarUpload } from "@/controllers/use-avatar-upload";
import { AVATAR_TYPES } from "@/lib/avatar-crop";
import { useT } from "@/i18n/I18nProvider";
import { SAFETY_STARTING_LINE } from "@/models/repositories/upload";
import type { Account } from "@/models";
import type { AccountPatch } from "@/models/repositories/account-repo";
import { Camera, Images, Trash2 } from "@/components/icons";
import { useRef, useState, type ChangeEvent, type RefObject } from "react";

export interface ProfilePhotoFieldProps {
  account: Pick<Account, "avatar_url" | "display_name">;
  /** Saves the account change and hands the new account to the signed-in copy. */
  save: (patch: AccountPatch) => Promise<unknown>;
}

export function ProfilePhotoField({ account, save }: ProfilePhotoFieldProps) {
  const t = useT();
  const touch = useMediaQuery("(pointer: coarse)");
  const [menuOpen, setMenuOpen] = useState(false);
  const library = useRef<HTMLInputElement>(null);
  const camera = useRef<HTMLInputElement>(null);
  const { phase, pickProblem, pick, upload, remove, retry, cancel } =
    useAvatarUpload(save);

  const working = phase.name === "uploading" || phase.name === "removing";
  const hasPhoto = Boolean(account.avatar_url);
  const percent =
    phase.name === "uploading" ? Math.round(phase.progress * 100) : 0;
  const line =
    phase.name === "uploading"
      ? phase.step === "sending"
        ? t("Uploading… {percent}%", { percent })
        : phase.step === "starting"
          ? t(SAFETY_STARTING_LINE)
          : phase.step === "checking"
            ? t("Checking your photo…")
            : t("Saving…")
      : phase.name === "removing"
        ? t("Removing your photo…")
        : null;
  const problem = phase.name === "error" ? phase.message : pickProblem;

  const choose = (input: RefObject<HTMLInputElement | null>) => {
    setMenuOpen(false);
    input.current?.click();
  };
  const onFile = (event: ChangeEvent<HTMLInputElement>) => {
    pick(event.target.files?.[0]);
    event.target.value = "";
  };

  return (
    <div
      className="flex flex-col items-center gap-2 py-2"
      data-testid="profile-photo"
    >
      <div className="relative size-24" aria-busy={working || undefined}>
        <Avatar
          size={96}
          src={account.avatar_url}
          name={account.display_name}
        />
        {phase.name === "uploading" ? (
          <>
            {/* eslint-disable-next-line @next/next/no-img-element -- a local object URL of the cropped square */}
            <img
              data-image-size="local"
              src={phase.preview}
              alt=""
              data-testid="photo-preview"
              className="absolute inset-0 size-24 rounded-pill object-cover"
            />
            <span
              role="status"
              aria-label={t("Uploading")}
              className="absolute inset-0 overflow-hidden rounded-pill"
            >
              <SkeletonBlock onMedia className="size-full opacity-60" />
            </span>
          </>
        ) : phase.name === "removing" ? (
          <span
            role="status"
            aria-label={t("Removing your photo…")}
            className="absolute inset-0 overflow-hidden rounded-pill"
          >
            <SkeletonBlock onMedia className="size-full opacity-60" />
          </span>
        ) : null}
      </div>

      {phase.name === "uploading" ? (
        <span
          role="progressbar"
          aria-label={t("Upload progress")}
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={percent}
          className="h-1 w-24 overflow-hidden rounded-pill bg-border"
        >
          <span
            data-testid="upload-progress"
            className="block h-full bg-accent-gradient transition-[width] duration-120 ease-standard motion-reduce:transition-none"
            style={{ width: `${percent}%` }}
          />
        </span>
      ) : null}

      <p
        aria-live="polite"
        className="text-center text-caption text-text-2 empty:hidden"
      >
        {line}
      </p>

      {problem ? (
        <div className="flex flex-col items-center gap-1">
          <p role="alert" className="text-center text-caption text-error">
            {problem}
          </p>
          {phase.name === "error" ? (
            <Button kind="ghost" size="sm" onClick={retry}>
              {t("Retry")}
            </Button>
          ) : null}
        </div>
      ) : null}

      <Button
        kind="ghost"
        disabled={working}
        onClick={() => setMenuOpen(true)}
        data-testid="change-photo"
      >
        {t("Change Photo")}
      </Button>

      <Sheet
        open={menuOpen}
        onOpenChange={setMenuOpen}
        title={t("Change Photo")}
      >
        <div role="menu" className="-mx-page divide-y divide-border">
          <MenuItem
            label={t("Choose from Library")}
            icon={Images}
            testId="photo-library"
            onSelect={() => choose(library)}
          />
          {touch ? (
            <MenuItem
              label={t("Take Photo")}
              icon={Camera}
              testId="photo-camera"
              onSelect={() => choose(camera)}
            />
          ) : null}
          {hasPhoto ? (
            <MenuItem
              label={t("Remove Photo")}
              icon={Trash2}
              destructive
              testId="photo-remove"
              onSelect={() => {
                setMenuOpen(false);
                remove();
              }}
            />
          ) : null}
        </div>
      </Sheet>

      <Sheet
        open={phase.name === "cropping"}
        onOpenChange={(open) => {
          if (!open) cancel();
        }}
        title={t("Move and Scale")}
      >
        {phase.name === "cropping" ? (
          <AvatarCropper src={phase.src} onCancel={cancel} onChoose={upload} />
        ) : null}
      </Sheet>

      <FileInput
        ref={library}
        accept={AVATAR_TYPES.join(",")}
        data-testid="photo-input"
        hidden
        onChange={onFile}
      />
      {touch ? (
        <FileInput
          ref={camera}
          accept="image/*"
          capture="user"
          data-testid="photo-camera-input"
          hidden
          onChange={onFile}
        />
      ) : null}
    </div>
  );
}
