// The pixel size of a PNG, JPEG or WebP picture, read from its header; null
// when the bytes are none of those. The TEST_MODE stand-in for the upload
// gate's check that a profile photo is square.
export function imageSize(
  bytes: Uint8Array,
): { width: number; height: number } | null {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const tag = (at: number, text: string) =>
    bytes.length >= at + text.length &&
    [...text].every((c, i) => bytes[at + i] === c.charCodeAt(0));
  if (bytes.length >= 24 && bytes[0] === 0x89 && tag(1, "PNG")) {
    return { width: view.getUint32(16), height: view.getUint32(20) };
  }
  if (bytes.length > 4 && bytes[0] === 0xff && bytes[1] === 0xd8) {
    let at = 2;
    while (at + 9 < bytes.length) {
      if (bytes[at] !== 0xff) return null;
      const marker = bytes[at + 1]!;
      const frame =
        marker >= 0xc0 &&
        marker <= 0xcf &&
        marker !== 0xc4 &&
        marker !== 0xc8 &&
        marker !== 0xcc;
      if (frame) {
        return {
          width: view.getUint16(at + 7),
          height: view.getUint16(at + 5),
        };
      }
      at += 2 + view.getUint16(at + 2);
    }
    return null;
  }
  if (tag(0, "RIFF") && tag(8, "WEBP") && bytes.length >= 30) {
    if (tag(12, "VP8X")) {
      return {
        width: 1 + (bytes[24]! | (bytes[25]! << 8) | (bytes[26]! << 16)),
        height: 1 + (bytes[27]! | (bytes[28]! << 8) | (bytes[29]! << 16)),
      };
    }
    if (tag(12, "VP8L")) {
      const bits = view.getUint32(21, true);
      return {
        width: 1 + (bits & 0x3fff),
        height: 1 + ((bits >> 14) & 0x3fff),
      };
    }
    if (tag(12, "VP8 ")) {
      return {
        width: view.getUint16(26, true) & 0x3fff,
        height: view.getUint16(28, true) & 0x3fff,
      };
    }
  }
  return null;
}

/** The gate's square test: width equals height within 1%. */
export function isSquare(size: { width: number; height: number }): boolean {
  const longest = Math.max(size.width, size.height);
  return longest > 0 && Math.abs(size.width - size.height) / longest <= 0.01;
}
