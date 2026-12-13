"use client";

// CarouselControls — the controls over a picture carousel: the "2/5" count at
// the top right and the previous and next arrows at the edges, each arrow
// shown only where there is a picture to go to. The feed card and the post
// detail draw them with this.
import { ChevronLeft, ChevronRight } from "@/components/icons";
import { IconButton } from "./IconButton";
import { useT } from "@/i18n/I18nProvider";

export function CarouselControls({
  index,
  count,
  onChange,
}: {
  index: number;
  count: number;
  onChange: (index: number) => void;
}) {
  const t = useT();
  return (
    <>
      <span
        data-testid="carousel-count"
        className="tnum absolute end-3 top-3 flex h-[22px] items-center rounded-pill bg-media-pill px-2 text-micro font-semibold text-on-media"
      >
        {index + 1}/{count}
      </span>
      {index > 0 ? (
        <IconButton
          size="sm"
          type="button"
          aria-label={t("Previous image")}
          onClick={(e) => {
            e.stopPropagation();
            onChange(index - 1);
          }}
          tone="float"
          className="absolute start-2 top-1/2 -translate-y-1/2"
        >
          <ChevronLeft size={18} />
        </IconButton>
      ) : null}
      {index < count - 1 ? (
        <IconButton
          size="sm"
          type="button"
          aria-label={t("Next image")}
          onClick={(e) => {
            e.stopPropagation();
            onChange(index + 1);
          }}
          tone="float"
          className="absolute end-2 top-1/2 -translate-y-1/2"
        >
          <ChevronRight size={18} />
        </IconButton>
      ) : null}
    </>
  );
}
