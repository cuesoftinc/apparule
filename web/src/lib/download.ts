// Saving a file from the browser: an address, or bytes already read.

/** Starts one download through an anchor click (a signed address, or a blob address). */
export function startDownload(url: string, filename: string): void {
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  link.rel = "noopener";
  document.body.appendChild(link);
  link.click();
  link.remove();
}

/** Saves bytes the app fetched with its own sign-in (a file the bearer guards). */
export function saveBlob(blob: Blob, filename: string): void {
  const url = URL.createObjectURL(blob);
  startDownload(url, filename);
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/** Browsers refuse a burst of downloads, so a list is started one by one with a gap. */
export const DOWNLOAD_GAP_MS = 350;
