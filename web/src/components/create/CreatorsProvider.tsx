"use client";

// The creators of the dashboard (pages.md D-7: story and Reel creators as
// modals): the Create menu, the capture screen, the story editor, the Reel
// details and the posting dialogs, all driven by one flow. The shell mounts it
// once, so a posting carries on while the person moves through the app.
import { useRouter } from "next/navigation";
import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { useAuth } from "@/auth/AuthContext";
import { useCreatorFlow } from "@/controllers/use-creator-flow";
import { hostingAccess } from "@/controllers/use-events";
import { useToasts } from "@/components/dashboard/toast-context";
import { useCapabilities } from "@/controllers/use-capabilities";
import { CAPABILITY_COPY } from "@/models/entities/capabilities";
import { CameraScreen } from "./CameraScreen";
import { CreateMenu, type CreateChoice } from "./CreateMenu";
import { CreatorDialog } from "./CreatorDialog";
import { CreatorState } from "./CreatorState";
import { LookPickerDialog } from "./LookPickerDialog";
import { PostingDialog } from "./PostingDialog";
import { ReelDetailsDialog } from "./ReelDetailsDialog";
import { StoryEditScreen } from "./StoryEditScreen";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

interface Creators {
  /** Opens the Create menu beside the control that was pressed. */
  openMenu: (anchor: HTMLElement | null) => void;
  openStory: () => void;
  openReel: () => void;
  /** The Create menu is open: the rail marks Create as the active item. */
  menuOpen: boolean;
}

const CreatorsContext = createContext<Creators>({
  menuOpen: false,
  openMenu: () => undefined,
  openStory: () => undefined,
  openReel: () => undefined,
});

export function useCreators(): Creators {
  return useContext(CreatorsContext);
}

export function CreatorsProvider({ children }: { children: ReactNode }) {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const { account } = useAuth();
  const flow = useCreatorFlow({ showToast });
  const capabilities = useCapabilities();
  const [menuAnchor, setMenuAnchor] = useState<HTMLElement | null>(null);
  const [menuOpen, setMenuOpen] = useState(false);

  const openMenu = useCallback((anchor: HTMLElement | null) => {
    setMenuAnchor(anchor);
    setMenuOpen(true);
  }, []);
  const { open } = flow;
  const openStory = useCallback(() => open("story"), [open]);
  const openReel = useCallback(() => open("reel"), [open]);

  const choose = (choice: CreateChoice) => {
    setMenuOpen(false);
    if (choice === "story") openStory();
    else if (choice === "reel") openReel();
    else if (choice === "sketch") router.push("/dashboard/designer/studio");
    else if (choice === "live") router.push("/dashboard/live/go");
    else router.push("/dashboard/create");
  };

  const value = useMemo(
    () => ({ openMenu, openStory, openReel, menuOpen }),
    [openMenu, openStory, openReel, menuOpen],
  );

  const { position, camera, media, kind } = flow;
  const title = kind === "story" ? tNow("Story Creator") : tNow("Reel Creator");

  const detailsDialog = (designer: boolean) =>
    media ? (
      <ReelDetailsDialog
        loading={flow.frames === null}
        designer={designer}
        clipMs={media.durationMs}
        trim={flow.trim}
        frames={flow.frames ?? []}
        cover={flow.cover}
        uploadedCover={flow.uploadedCover}
        caption={flow.caption}
        look={flow.look}
        checkFailed={flow.checkFailed}
        onTrim={flow.setTrim}
        onCover={flow.setCover}
        onUploadCover={flow.uploadCover}
        onCaption={flow.setCaption}
        onTagLook={() => flow.setPickerOpen(true)}
        onPost={flow.startPost}
        onBecomeDesigner={flow.goBecomeDesigner}
        onClose={flow.close}
      />
    ) : null;

  // What this deployment cannot store: a Reel needs the transcoder, a Story
  // the upload gate. The dialog says so plainly instead of opening a camera.
  const unavailable =
    kind === "reel"
      ? capabilities.reels
        ? null
        : CAPABILITY_COPY.reels
      : capabilities.uploads_images
        ? null
        : CAPABILITY_COPY.uploads_images;

  let screen: ReactNode = null;
  if (position?.stage === "capture") {
    if (unavailable) {
      screen = (
        <CreatorDialog
          open
          onOpenChange={(next) => {
            if (!next) flow.close();
          }}
          title={title}
          testId="creator-dialog"
        >
          <CreatorState
            kind="locked"
            state="capability-unavailable"
            className="py-12"
            title={unavailable.title}
            body={unavailable.body}
            actionLabel={t("Close")}
            onAction={flow.close}
          />
        </CreatorDialog>
      );
    } else if (kind === "reel" && !flow.designer) {
      screen = (
        <CreatorDialog
          open
          onOpenChange={(next) => {
            if (!next) flow.close();
          }}
          title={t("New Reel")}
          testId="creator-dialog"
        >
          <CreatorState
            kind="locked"
            state="reel-no-access"
            className="py-12"
            title={t("Reels are for designers")}
            body={t("Become a designer to post Reels and tag your looks.")}
            actionLabel={t("Become a Designer")}
            actionHref="/dashboard/designer/onboarding"
            onAction={flow.goBecomeDesigner}
          />
        </CreatorDialog>
      );
    } else if (camera.status === "denied") {
      screen = (
        <CreatorDialog
          open
          onOpenChange={(next) => {
            if (!next) flow.close();
          }}
          title={title}
          testId="creator-dialog"
        >
          <CreatorState
            kind="camera"
            state="camera-denied"
            title={t("Allow camera access")}
            body={t("Turn on camera and microphone access in Settings.")}
            actionLabel={t("Open Settings")}
            onAction={camera.retry}
          />
        </CreatorDialog>
      );
    } else if (camera.status === "unavailable") {
      screen = (
        <CreatorDialog
          open
          onOpenChange={(next) => {
            if (!next) flow.close();
          }}
          title={title}
          testId="creator-dialog"
        >
          <CreatorState
            kind="error"
            state="camera-error"
            title={t("Couldn’t open the camera")}
            body={t("Close other apps that use the camera and try again.")}
            actionLabel={t("Try Again")}
            onAction={camera.retry}
            primary
          />
        </CreatorDialog>
      );
    } else {
      screen = (
        <CameraScreen
          kind={kind}
          camera={camera}
          starting={camera.status === "starting"}
          designer={flow.designer}
          videoAvailable={capabilities.uploads_video}
          reelAvailable={capabilities.reels}
          limitNote={flow.limitNote}
          onClose={flow.close}
          onKind={flow.switchKind}
          onCaptured={flow.accept}
          onGalleryError={() =>
            flow.setLimitNote("Couldn’t read that file. Try another.")
          }
          lookTagged={flow.look !== null}
          onTagLook={() => flow.setPickerOpen(true)}
        />
      );
    }
  } else if (position?.stage === "edit" && media) {
    screen = (
      <StoryEditScreen
        media={media}
        text={flow.text}
        onText={flow.setText}
        look={flow.look}
        onTagLook={flow.designer ? () => flow.setPickerOpen(true) : null}
        audience={flow.audience}
        onAudience={flow.setAudience}
        canEveryone={flow.canEveryone}
        failed={flow.editFailed}
        onClose={flow.close}
        onRetry={flow.retryCapture}
        onPost={flow.startPost}
      />
    );
  } else if (position?.stage === "details" && media) {
    screen = detailsDialog(flow.designer);
  } else if (
    position?.stage === "posting" &&
    flow.postingOpen &&
    flow.job?.phase === "gone" &&
    flow.job.designerRequired &&
    media
  ) {
    screen = detailsDialog(false);
  } else if (position?.stage === "posting" && flow.postingOpen && flow.job) {
    const shown = flow.jobMedia ?? media;
    screen = (
      <PostingDialog
        job={flow.job}
        preview={shown?.posterUrl || shown?.previewUrl || null}
        thumb={shown?.posterUrl || shown?.previewUrl || null}
        mediaKind={shown?.kind ?? "photo"}
        onDone={flow.leavePosting}
        onDismiss={
          flow.job.phase === "failed" ? flow.dismissFailed : flow.cancelPosting
        }
        onCancel={flow.cancelPosting}
        onTryAgain={flow.retryPosting}
        onReview={() => void flow.askForReview()}
        onReplace={flow.replaceMedia}
        onHome={flow.goHome}
      />
    );
  }

  return (
    <CreatorsContext.Provider value={value}>
      {children}
      <CreateMenu
        anchor={menuAnchor}
        open={menuOpen}
        designer={flow.designer}
        organiser={hostingAccess(account) === "allowed"}
        onChoose={choose}
        onClose={() => setMenuOpen(false)}
      />
      {screen}
      <LookPickerDialog
        open={flow.pickerOpen}
        onOpenChange={flow.setPickerOpen}
        looks={flow.looks.state}
        selectedId={flow.look?.postId ?? null}
        onSelect={flow.setLook}
        onRetry={flow.looks.reload}
      />
    </CreatorsContext.Provider>
  );
}
