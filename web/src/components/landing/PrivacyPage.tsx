"use client";

import { SUPPORT_EMAIL } from "@/lib/support";
import { ty } from "./landing-type";
import { PRIVACY_PAGE, PRIVACY_SECTIONS } from "./public-pages-content";
import { PublicPage } from "./PublicPage";
import { FactList, LinkList, PublicHeader, TextLink } from "./PublicParts";
import { LandingButton, Section } from "./parts";

const SIDE = "grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]";
const PAIR = "grid gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-4";

// Apparule Privacy: what is collected, who sees a snapshot of your
// measurements, how long photos are kept and where to use your rights, each
// part a reading of the full Privacy Notice, which it links.
export function PrivacyPage() {
  const page = PRIVACY_PAGE;
  const ids = PRIVACY_SECTIONS;
  return (
    <PublicPage>
      <Section tone="ground" labelledBy="privacy-heading">
        <div className="flex flex-col gap-10">
          <PublicHeader
            {...page.header}
            titleId="privacy-heading"
            headingLevel="h1"
          />
          <LandingButton href={page.notice.href} className="self-center">
            {page.notice.title}
          </LandingButton>
        </div>
      </Section>
      <Section id={ids.collected} tone="surface" labelledBy="collected-heading">
        <div className={SIDE}>
          <PublicHeader
            eyebrow={page.collected.eyebrow}
            title={page.collected.title}
            subtitle={page.collected.subtitle}
            titleId="collected-heading"
          />
          <FactList
            facts={page.collected.facts}
            labelledBy="collected-heading"
            mark="neutral"
          />
        </div>
      </Section>
      <Section id={ids.photos} tone="ground" labelledBy="photos-heading">
        <div className="flex flex-col gap-8 min-[744px]:gap-10">
          <PublicHeader
            eyebrow={page.photos.eyebrow}
            title={page.photos.title}
            subtitle={page.photos.subtitle}
            titleId="photos-heading"
          />
          <div data-grid="photo-lists" className={PAIR}>
            {[
              { id: "sees-heading", ...page.photos.sees },
              { id: "retention-heading", ...page.photos.retention },
            ].map((group) => (
              <div key={group.id} className="flex min-w-0 flex-col gap-4">
                <h3 id={group.id} className={ty("heading")}>
                  {group.title}
                </h3>
                <FactList
                  facts={group.facts}
                  labelledBy={group.id}
                  mark="neutral"
                  className="flex-1"
                />
              </div>
            ))}
          </div>
        </div>
      </Section>
      <Section id={ids.rights} tone="surface" labelledBy="rights-heading">
        <div className={SIDE}>
          <div className="flex flex-col gap-4">
            <PublicHeader
              eyebrow={page.rights.eyebrow}
              title={page.rights.title}
              subtitle={page.rights.subtitle}
              titleId="rights-heading"
            />
            <TextLink href={`mailto:${SUPPORT_EMAIL}`}>
              {SUPPORT_EMAIL}
            </TextLink>
          </div>
          <LinkList links={page.rights.links} labelledBy="rights-heading" />
        </div>
      </Section>
    </PublicPage>
  );
}
