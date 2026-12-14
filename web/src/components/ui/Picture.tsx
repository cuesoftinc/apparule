"use client";

// Picture — an API picture with its ladder. The srcset lists each WebP copy
// once, labelled with its real width (320w, 640w, 1080w), so the browser
// picks by true size; next/image would label the copies with its config
// widths instead. A copy that fails to load (a picture stored before its
// ladder) falls back to the master, so the slot never stays empty for want of
// a rung. With no ladder: a demo picture keeps next/image's srcset (its files
// are the config widths), any other picture is one URL with no srcset.
import Image, { getImageProps, type ImageProps } from "next/image";
import { useState } from "react";
import { preload } from "react-dom";
import {
  hasSizedCopies,
  ladderSrcSet,
  pictureUrl,
  type PictureRung,
} from "@/lib/picture";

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
  if (!rungs?.length) {
    return (
      <Image
        {...props}
        src={src}
        alt={alt}
        unoptimized={props.unoptimized ?? !hasSizedCopies(src)}
        onError={onError}
      />
    );
  }
  return (
    <LadderImg
      {...props}
      src={src}
      alt={alt}
      rungs={rungs}
      onFail={() => setMasterOnly(true)}
    />
  );
}

function LadderImg({
  src,
  alt,
  rungs,
  onFail,
  ...props
}: Omit<PictureProps, "variants" | "onError"> & {
  rungs: readonly PictureRung[];
  onFail: () => void;
}) {
  const { props: img } = getImageProps({
    ...props,
    src,
    alt,
    loader: ({ width }) => pictureUrl(src, width, rungs),
  });
  const srcSet = ladderSrcSet(rungs);
  const widest = rungs.reduce((a, b) => (b.width > a.width ? b : a));
  if (props.priority || props.preload) {
    preload(widest.url, {
      as: "image",
      imageSrcSet: srcSet,
      imageSizes: img.sizes,
      fetchPriority: "high",
    });
  }
  return (
    // eslint-disable-next-line @next/next/no-img-element -- next/image cannot take a srcset; the ladder labels its own widths
    <img {...img} src={widest.url} srcSet={srcSet} alt={alt} onError={onFail} />
  );
}
