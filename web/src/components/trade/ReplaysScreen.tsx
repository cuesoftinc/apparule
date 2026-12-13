"use client";

// Replays held for verified press: the list, and the one being played.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Play } from "@/components/icons";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { HlsVideo } from "@/components/media/HlsVideo";
import { useHlsSupported } from "@/components/media/use-hls";
import { usePressReplays } from "@/controllers/use-trade";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { useT } from "@/i18n/I18nProvider";
import type { PressReplay } from "@/models/entities/trade";
import { ErrorState } from "@/components/ui/ErrorState";

function Player({ replay }: { replay: PressReplay }) {
  const t = useT();
  const supported = useHlsSupported();
  const [failed, setFailed] = useState(false);
  const { manifest_url: manifest, poster_url: poster } = replay.playback;
  if (replay.playback.state !== "ready" || !manifest) {
    return (
      <p className="px-page py-2 text-body text-text-2" role="status">
        {t("webReplayProcessing")}
      </p>
    );
  }
  if (!supported || failed) {
    return (
      <p className="px-page py-2 text-body text-text-2" role="status">
        {t("webReplayUnsupported")}
      </p>
    );
  }
  return (
    <HlsVideo
      data-testid="replay-video"
      manifest={manifest}
      onFail={() => setFailed(true)}
      poster={poster}
      controls
      playsInline
      preload="metadata"
      aria-label={replay.caption}
      className="mx-4 aspect-video w-[calc(100%-2rem)] rounded-lg bg-black"
    />
  );
}

export function ReplaysScreen() {
  const t = useT();
  const router = useRouter();
  const replays = usePressReplays();
  const [open, setOpen] = useState<string | null>(null);
  const state = replays.state;
  return (
    <section
      aria-label={t("pressReplaysTitle")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="press-replays"
    >
      <PageHeader
        title={t("pressReplaysTitle")}
        back={{ onBack: () => router.back() }}
      />
      {state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : state.status === "denied" ? (
        <p className="px-page pt-2 text-body text-text-2">
          {t("pressReplaysLocked")}
        </p>
      ) : state.status === "error" ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={replays.reload}
        />
      ) : state.data.length === 0 ? (
        <p className="px-page pt-2 text-body text-text-2">
          {t("pressReplaysEmpty")}
        </p>
      ) : (
        <div className="flex flex-col pb-6">
          {state.data.map((replay) => (
            <div key={replay.id}>
              <SettingsRow
                icon={Play}
                title={replay.caption}
                subtitle={replay.designer.display_name}
                chevron={false}
                onClick={() => setOpen(open === replay.id ? null : replay.id)}
              />
              {open === replay.id ? <Player replay={replay} /> : null}
            </div>
          ))}
          <PagedFooter
            hasMore={replays.more.hasMore}
            loading={replays.more.loadingMore}
            failed={replays.more.loadMoreFailed}
            onLoadMore={replays.more.loadMore}
            count={state.data.length}
            skeleton={<RowsSkeleton sections={[2]} head={false} />}
            testId="replays-footer"
          />
        </div>
      )}
    </section>
  );
}
