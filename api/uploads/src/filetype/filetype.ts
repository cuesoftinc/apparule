export interface Detected {
  contentType: "image/jpeg" | "image/png" | "image/webp";
}

const startsWith = (data: Buffer, bytes: number[], offset = 0): boolean =>
  data.length >= offset + bytes.length &&
  bytes.every((b, i) => data[offset + i] === b);

/**
 * Image type from magic bytes, never from the name or the client's
 * Content-Type: JPEG, PNG or WebP. HEIC is not taken: the stock sharp build
 * has no HEVC decoder, so the re-encode could not read it (iPhones hand the
 * system picker's JPEG over anyway).
 */
export const detect = (data: Buffer): Detected | null => {
  if (startsWith(data, [0xff, 0xd8, 0xff]))
    return { contentType: "image/jpeg" };
  if (startsWith(data, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))
    return { contentType: "image/png" };
  if (
    startsWith(data, [0x52, 0x49, 0x46, 0x46]) &&
    startsWith(data, [0x57, 0x45, 0x42, 0x50], 8)
  ) {
    return { contentType: "image/webp" };
  }
  return null;
};
