"use client";

// Discover "Runways and Events" controller: the streams on air, the next
// scheduled ones and the replays, in the order the rail draws them.
import { useCallback, useEffect, useState } from "react";
import type { LiveHome, LiveReplay, LiveStream } from "@/models";
import { liveRepo } from "@/models/repositories/live-repo";

export type LiveTileItem =
  | { kind: "live"; stream: LiveStream }
  | { kind: "upcoming"; stream: LiveStream }
  | { kind: "replay"; reel: LiveReplay };

export function tilesOf(board: LiveHome): LiveTileItem[] {
  return [
    ...board.now.map((stream): LiveTileItem => ({ kind: "live", stream })),
    ...board.upcoming.map((stream): LiveTileItem => ({
      kind: "upcoming",
      stream,
    })),
    ...board.replays.map((reel): LiveTileItem => ({ kind: "replay", reel })),
  ];
}

export function useLiveBoard() {
  const [tiles, setTiles] = useState<LiveTileItem[]>([]);
  const [loading, setLoading] = useState(true);

  const load = useCallback(() => {
    return liveRepo.home().then(
      (board) => {
        setTiles(tilesOf(board));
        setLoading(false);
      },
      () => {
        // The rail is a nicety: a failed board leaves the section out.
        setTiles([]);
        setLoading(false);
      },
    );
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  return { tiles, loading };
}
