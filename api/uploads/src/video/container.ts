/**
 * The only containers a clip may arrive in, found from its magic bytes (never
 * the file name or the client's Content-Type) and then forced on ffmpeg with
 * `-f`, so it never probes: a playlist (HLS, concat, DASH), an image
 * sequence or a network URL listed inside a file is not a demuxer it may use.
 */
export type VideoContainer = "mp4" | "matroska";

/** The demuxer name `-f` takes for each container. */
export const DEMUXER: Record<VideoContainer, string> = {
  mp4: "mov",
  matroska: "matroska",
};

// ISO base media files that hold stills, not clips.
const STILL_BRANDS = ["heic", "heix", "mif1", "msf1", "heif", "avif", "avis"];
const EBML = [0x1a, 0x45, 0xdf, 0xa3];

export const detectVideoContainer = (data: Buffer): VideoContainer | null => {
  if (data.length >= 12 && data.subarray(4, 8).toString("latin1") === "ftyp") {
    const brand = data.subarray(8, 12).toString("latin1");
    return STILL_BRANDS.includes(brand) ? null : "mp4";
  }
  if (data.length >= 16 && EBML.every((byte, i) => data[i] === byte)) {
    // The EBML header names its document type: matroska or webm.
    const head = data.subarray(0, 64).toString("latin1");
    return head.includes("matroska") || head.includes("webm")
      ? "matroska"
      : null;
  }
  return null;
};
