// MarketingFooter — design.md §8.2b marketing kit, laid out to the org
// "Marketing nav, footer & theme parity canon" (ratified
// 2026-07-19): brand block + 4 link columns (Product · Docs · Community ·
// Legal) + legal bar (verbatim © line · security policy · language).
// pages.md A10's privacy/terms/clause links live in the Legal column now.
import clsx from "clsx";
import { ShieldCheck } from "@/components/icons";
import { TRY_CLOUD_HREF } from "@/lib/cloud";
import { PRIVACY_NOTICE_URL, TERMS_URL } from "@/lib/support";
import { BrandWordmark } from "./BrandWordmark";
import { CopyrightYear } from "./CopyrightYear";
import { LanguageSelect } from "./LanguageSelect";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface FooterColumn {
  heading: string;
  links: { label: string; href: string }[];
}

// Canonical link set — URLs are the ratified, verified-200 targets.
const DEFAULT_COLUMNS: FooterColumn[] = [
  {
    heading: N_("Product"),
    links: [
      { label: N_("Features"), href: "/#product" },
      { label: N_("Try Cloud"), href: TRY_CLOUD_HREF },
      { label: N_("Self Host"), href: "/#self-host" },
      { label: N_("For designers"), href: "/#designers" },
    ],
  },
  {
    heading: N_("Docs"),
    links: [
      { label: N_("Docs"), href: "https://cuesoft.gitbook.io/apparule" },
      {
        label: N_("Quickstart"),
        href: "https://cuesoft.gitbook.io/apparule/setup",
      },
      // In-product Scalar reference (F0-8) — renders docs/api/openapi.yaml.
      { label: N_("API reference"), href: "/docs/api" },
      {
        label: N_("Self-host guide"),
        href: "https://cuesoft.gitbook.io/apparule/system/deployment",
      },
    ],
  },
  {
    heading: N_("Community"),
    links: [
      { label: "GitHub", href: "https://github.com/cuesoftinc/apparule" },
      { label: "Discord", href: "https://discord.gg/CDfZxxrxbb" },
      {
        label: N_("Roadmap"),
        href: "https://cuesoft.gitbook.io/apparule/product/roadmap",
      },
      { label: "CueLABS™", href: "https://cuelabs.cuesoft.io" },
    ],
  },
  {
    heading: N_("Legal"),
    links: [
      { label: N_("Privacy"), href: PRIVACY_NOTICE_URL },
      { label: N_("Terms"), href: TERMS_URL },
      { label: N_("Status"), href: "https://status.cuesoft.io" },
    ],
  },
];

export interface MarketingFooterProps {
  columns?: FooterColumn[];
  className?: string;
}

export function MarketingFooter({
  columns = DEFAULT_COLUMNS,
  className,
}: MarketingFooterProps) {
  const t = useT();
  return (
    <footer className={clsx("border-t border-border px-6 py-12", className)}>
      {/* Canonical 1080 content column (design.md container canon) —
          max-w-5xl (1024) drifted off the section grid (W2.1 live-QA). */}
      <div className="mx-auto grid max-w-[1080px] grid-cols-2 gap-8 md:grid-cols-5">
        <div className="col-span-2 md:col-span-1">
          <BrandWordmark className="block h-7 w-auto" />
          <p className="mt-2 text-caption text-text-2">
            {t(
              "AI body measurement and made-to-measure fashion — open-source.",
            )}
          </p>
        </div>
        {columns.map((column) => (
          <div key={column.heading}>
            <h3 className="text-body font-semibold text-text">
              {column.heading}
            </h3>
            <ul className="mt-3 flex flex-col gap-2">
              {column.links.map((link) => (
                <li key={link.label}>
                  <a
                    href={link.href}
                    className="text-body text-text-2 hover:text-text"
                  >
                    {link.label}
                  </a>
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>
      {/* Legal bar layout (parity canon; Figma master 98:1248): verbatim
          © line left · [Security policy · English ▾] cluster right
          (Security affordance 328:8010 sits with the language selector).
          flex-wrap keeps the cluster flowing under the © line at 390. */}
      <div className="mx-auto mt-10 flex max-w-[1080px] flex-wrap items-center justify-between gap-x-6 gap-y-2 border-t border-border pt-6 text-caption text-text-2">
        {/* Verbatim legal line (ruling C39): © Cuesoft Inc. YEAR. Apparule™ is
            a Product of Cuesoft Inc. All Rights Reserved. */}
        <span>
          ©{" "}
          <a
            href="https://cuesoft.io"
            target="_blank"
            rel="noreferrer"
            className="hover:text-text"
          >
            {t("Cuesoft Inc.")}
          </a>{" "}
          <CopyrightYear />
          {t(". Apparule™ is a Product of")}{" "}
          <a
            href="https://cuesoft.io"
            target="_blank"
            rel="noreferrer"
            className="hover:text-text"
          >
            {t("Cuesoft Inc.")}
          </a>{" "}
          {t("All Rights Reserved.")}
        </span>
        <div
          data-testid="legal-bar-utilities"
          className="flex flex-wrap items-center gap-x-6 gap-y-2"
        >
          <a
            href="https://github.com/cuesoftinc/apparule/blob/main/SECURITY.md"
            target="_blank"
            rel="noreferrer"
            className="flex items-center gap-1 hover:text-text"
          >
            <ShieldCheck size={14} aria-hidden />

            {t("Security policy")}
          </a>
          <LanguageSelect />
        </div>
      </div>
    </footer>
  );
}
