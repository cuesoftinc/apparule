// The Try On loading layout: the same frame as the loaded screen, with a
// block where each part will be (R35): tabs, the picture's box, its lines,
// title and price, fabric, colour row, Order This.
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import {
  TRY_ON_PHOTO_BOX,
  TRY_ON_PHOTO_FOOT,
  TRY_ON_STAGE_HEIGHT,
  TryOnLayout,
} from "./TryOnLayout";

/** The 3D stage's loading block, with an optional message over it. */
export function TryOnStageSkeleton({ message }: { message?: string }) {
  return (
    <div className="relative">
      <SkeletonBlock className={`${TRY_ON_STAGE_HEIGHT} w-full rounded-card`} />
      {message ? (
        <p
          role="status"
          data-testid="try-on-message"
          className="absolute inset-0 grid place-items-center px-6 text-center text-body font-semibold text-text"
        >
          {message}
        </p>
      ) : null}
    </div>
  );
}

/** The loading skeleton of the picture: the exact box the picture fills. */
export function TryOnPhotoSkeleton() {
  return (
    <div className="flex flex-col gap-4">
      <div
        data-testid="try-on-photo-box"
        className={`${TRY_ON_PHOTO_BOX} mx-auto`}
      >
        <SkeletonBlock className="size-full rounded-card" />
      </div>
      <div className={`${TRY_ON_PHOTO_FOOT} flex flex-col gap-2`}>
        <Skeleton kind="line" className="h-4 w-1/3" />
        <Skeleton kind="line" className="h-4 w-2/3" />
      </div>
    </div>
  );
}

export function TryOnControlsSkeleton() {
  return (
    <>
      <div data-slot="title" className="flex flex-col gap-2">
        <Skeleton kind="line" className="h-6 w-2/3" />
        <Skeleton kind="line" className="h-4 w-1/2" />
        <Skeleton kind="line" className="h-5 w-1/4" />
      </div>
      <div data-slot="fabric" className="flex flex-col gap-2">
        <Skeleton kind="line" className="h-4 w-16" />
        <SkeletonBlock className="h-11 w-full rounded-card" />
      </div>
      <div data-slot="colour" className="flex flex-col gap-2">
        <Skeleton kind="line" className="h-4 w-16" />
        <div className="flex flex-wrap gap-3">
          {Array.from({ length: 9 }, (_, i) => (
            <Skeleton key={i} kind="avatar" className="size-9" />
          ))}
        </div>
      </div>
      <div data-slot="order">
        <SkeletonBlock className="h-11 w-full rounded-card" />
      </div>
    </>
  );
}

export function TryOnSkeleton({
  message,
  tabs = true,
}: {
  message?: string;
  /** The Photo and 3D tabs with the picture's box; false is the 3D stage alone. */
  tabs?: boolean;
}) {
  return (
    <div aria-busy="true" data-testid="try-on-loading">
      <TryOnLayout
        stage={
          tabs ? (
            <div className="flex flex-col gap-4">
              <div data-slot="tabs">
                <SkeletonBlock className="h-11 w-full" />
              </div>
              <div data-slot="panel">
                <TryOnPhotoSkeleton />
              </div>
            </div>
          ) : (
            <TryOnStageSkeleton message={message} />
          )
        }
        controls={<TryOnControlsSkeleton />}
      />
    </div>
  );
}
