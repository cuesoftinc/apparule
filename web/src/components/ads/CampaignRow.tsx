"use client";

// Campaign Row (Figma): the creative's thumbnail, the campaign name, its
// status badge with spend or start, and a chevron. In the Ads Manager list
// (`inList`) the row opens the campaign beside the list from 880: there it
// drops the chevron and the open campaign's row is marked.
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { ChevronRight, ImageOff } from "@/components/icons";
import type { AdCampaign } from "@/models/entities/ads";
import { AdsStatusBadge } from "./AdsStatusBadge";
import { SELECTED_ROW } from "@/components/ui/selected-row";
import { campaignMeta } from "./ads-format";

export function CampaignThumb({
  src,
  alt,
  className,
}: {
  src?: string;
  alt: string;
  className?: string;
}) {
  return (
    <span
      className={clsx(
        "relative block size-[54px] shrink-0 overflow-hidden rounded-card bg-raised",
        className,
      )}
    >
      {src ? (
        <Image src={src} alt={alt} fill sizes="54px" className="object-cover" />
      ) : (
        <span className="absolute inset-0 grid place-items-center text-text-2">
          <ImageOff size={20} aria-hidden />
        </span>
      )}
    </span>
  );
}

export function CampaignRow({
  campaign,
  href,
  selected = false,
  inList = false,
  metaOverride,
  className,
}: {
  campaign: AdCampaign;
  href: string;
  /** The campaign open in the detail beside the list. */
  selected?: boolean;
  /** A row of the manager's list, whose detail opens beside it from 880. */
  inList?: boolean;
  metaOverride?: string;
  className?: string;
}) {
  return (
    <Link
      href={href}
      aria-current={selected ? "true" : undefined}
      data-testid="campaign-row"
      data-selected={selected || undefined}
      className={clsx(
        "group flex cursor-pointer items-center gap-3.5 rounded-card py-2 ps-3 pe-2",
        "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none",
        // in the manager's list the row bleeds 16 px with a 16 px inset, as
        // the Orders cards and the Settings rows do
        inList && "md:rounded-2xl md:ps-4 md:pe-4",
        selected && SELECTED_ROW,
        className,
      )}
    >
      <CampaignThumb src={campaign.creative.media_url} alt="" />
      <span className="flex min-w-0 flex-1 flex-col gap-1">
        <span className="truncate text-body-lg font-semibold text-text">
          {campaign.name}
        </span>
        <span className="flex min-w-0 items-center gap-2">
          <AdsStatusBadge status={campaign.status} />
          <span className="truncate text-caption text-text-2">
            {metaOverride ?? campaignMeta(campaign)}
          </span>
        </span>
      </span>
      <ChevronRight
        size={20}
        className={clsx("shrink-0 text-text-2", inList && "min-[880px]:hidden")}
        aria-hidden
      />
    </Link>
  );
}
