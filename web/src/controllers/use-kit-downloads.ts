"use client";

// Press kit downloads (R122): one file with a fresh signed address, or every
// file one after another. Verified press, the kit's owner and staff only.
import { useCallback, useState } from "react";
import { DOWNLOAD_GAP_MS, startDownload } from "@/lib/download";
import { pressRepo } from "@/models/repositories/trade-repo";

const wait = (ms: number) => new Promise((done) => setTimeout(done, ms));

export function useKitDownloads(kitId: string | undefined) {
  /** The file being prepared, "all" for the whole kit, or null. */
  const [busy, setBusy] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);

  const one = useCallback(
    async (fileId: string) => {
      if (!kitId) return false;
      setBusy(fileId);
      setFailed(false);
      try {
        const file = await pressRepo.kitFile(kitId, fileId);
        startDownload(file.url, file.filename);
        return true;
      } catch {
        setFailed(true);
        return false;
      } finally {
        setBusy(null);
      }
    },
    [kitId],
  );

  const all = useCallback(async () => {
    if (!kitId) return false;
    setBusy("all");
    setFailed(false);
    try {
      const bundle = await pressRepo.kitDownloads(kitId);
      for (const [index, file] of bundle.files.entries()) {
        if (index > 0) await wait(DOWNLOAD_GAP_MS);
        startDownload(file.url, file.filename);
      }
      return bundle.files.length > 0;
    } catch {
      setFailed(true);
      return false;
    } finally {
      setBusy(null);
    }
  }, [kitId]);

  return { busy, failed, one, all };
}
