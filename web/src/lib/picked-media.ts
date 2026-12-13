// A photo or clip picked from the device, read for the creators: the same
// types and the same reading whether it comes from the camera screen's gallery
// button or from the upload button of a screen with no camera.
import type { CapturedMedia } from "@/controllers/use-creator-camera";
import { readClip } from "@/lib/clip";

const IMAGE_ACCEPT = "image/jpeg,image/png,image/webp";
const GALLERY_ACCEPT = `${IMAGE_ACCEPT},video/mp4,video/quicktime,video/webm`;

/** The file types the picker offers; clips only where the deployment takes video. */
export const pickerAccept = (videoAvailable: boolean) =>
  videoAvailable ? GALLERY_ACCEPT : IMAGE_ACCEPT;

/**
 * The media of a picked file, or the kind of file that could not be read. The
 * length limits are the creator flow's, applied when the media is accepted.
 */
export async function readPicked(
  file: File,
  videoAvailable: boolean,
): Promise<{ media: CapturedMedia } | { failed: "photo" | "video" }> {
  if (file.type.startsWith("image/")) {
    const url = URL.createObjectURL(file);
    return {
      media: {
        file,
        previewUrl: url,
        kind: "photo",
        durationMs: 0,
        posterUrl: url,
      },
    };
  }
  if (!videoAvailable) return { failed: "photo" };
  try {
    const clip = await readClip(file);
    return {
      media: {
        file,
        previewUrl: clip.url,
        kind: "video",
        durationMs: clip.durationMs,
        posterUrl: clip.posterUrl,
      },
    };
  } catch {
    return { failed: "video" };
  }
}
