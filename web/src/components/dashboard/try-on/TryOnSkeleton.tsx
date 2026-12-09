// The Try On loading layout: the same frame as the loaded screen, with a
// block where each part will be (R35): stage, title and price, fabric,
// colour row, Order This.
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { TRY_ON_STAGE_HEIGHT, TryOnLayout } from "./TryOnLayout";

export function TryOnSkeleton({ message }: { message?: string }) {
  return (
    <div aria-busy="true" data-testid="try-on-loading">
      <TryOnLayout
        stage={
          <div className="relative">
            <SkeletonBlock
              className={`${TRY_ON_STAGE_HEIGHT} w-full rounded-card`}
            />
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
        }
        controls={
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
        }
      />
    </div>
  );
}
