"use client";

// Picture — next/image for an API picture with a ladder: every srcset width
// maps to the narrowest WebP copy that covers it, and a copy that fails to
// load (a picture stored before its ladder) falls back to the master, so the
// slot never stays empty for want of a rung.
import Image, { type ImageProps } from "next/image";
import { useState } from "react";
import { pictureUrl, type PictureRung } from "@/lib/picture";

export type PictureProps = Omit<ImageProps, "src" | "loader"> & {
  src: string;
  /** The API's `variants` for this picture, narrowest first. */
  variants?: readonly PictureRung[];
};

export function Picture({
  src,
  alt,
  variants,
  onError,
  ...props
}: PictureProps) {
  const [masterOnly, setMasterOnly] = useState(false);
  const rungs = masterOnly ? undefined : variants;
  return (
    <Image
      {...props}
      src={src}
      alt={alt}
      loader={({ width }) => pictureUrl(src, width, rungs)}
      onError={(event) => {
        if (rungs?.length) setMasterOnly(true);
        else onError?.(event);
      }}
    />
  );
}
