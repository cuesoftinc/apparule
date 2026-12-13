"use client";

import clsx from "clsx";
import { KEPT_ANCHOR } from "@/lib/account-deletion";
import { ty } from "./landing-type";
import { DELETE_PAGE } from "./public-pages-content";
import { PublicPage } from "./PublicPage";
import {
  FactList,
  InfoCard,
  PublicHeader,
  Steps,
  TextLink,
} from "./PublicParts";
import { LandingButton, Section } from "./parts";

// Delete Your Apparule Account: the three ways to ask (app, web, email), what
// happens next, then what is deleted beside what is kept. Only what is deleted
// wears the check; the rules and what is kept wear the neutral mark.
export function DeleteAccountPage() {
  const page = DELETE_PAGE;
  return (
    <PublicPage>
      <Section tone="ground" labelledBy="delete-heading">
        <div className="flex flex-col gap-10">
          <PublicHeader
            {...page.header}
            titleId="delete-heading"
            headingLevel="h1"
          />
          <div
            data-grid="delete-ways"
            className="grid grid-cols-1 gap-3 min-[744px]:grid-cols-2 min-[744px]:gap-4 lg:grid-cols-3"
          >
            {page.ways.map((way) => (
              <InfoCard
                key={way.title}
                icon={way.icon}
                title={way.title}
                body={way.body}
                className={clsx(
                  way.steps.length === 0 &&
                    "min-[744px]:col-span-2 lg:col-span-1",
                )}
              >
                {way.steps.length > 0 ? <Steps steps={way.steps} /> : null}
                {"action" in way && way.action ? (
                  <div className="mt-auto w-full pt-4">
                    <LandingButton href={way.action.href} className="w-full">
                      {way.action.label}
                    </LandingButton>
                  </div>
                ) : null}
              </InfoCard>
            ))}
          </div>
        </div>
      </Section>
      <Section tone="surface" labelledBy="next-heading">
        <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
          <PublicHeader
            eyebrow={page.next.eyebrow}
            title={page.next.title}
            titleId="next-heading"
          />
          <FactList
            facts={page.next.facts}
            labelledBy="next-heading"
            mark="neutral"
          />
        </div>
      </Section>
      <Section tone="ground" labelledBy="deleted-heading">
        <div className="grid gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-4">
          {[
            { id: "deleted-heading", mark: "check" as const, ...page.deleted },
            { id: KEPT_ANCHOR, mark: "neutral" as const, ...page.kept },
          ].map((group) => (
            <div key={group.id} className="flex min-w-0 flex-col gap-4">
              <h2 id={group.id} className={ty("heading")}>
                {group.title}
              </h2>
              <FactList
                facts={group.facts}
                labelledBy={group.id}
                mark={group.mark}
                className="flex-1"
              />
            </div>
          ))}
        </div>
        <p
          className={clsx(
            ty("body"),
            "mt-8 flex flex-wrap items-center gap-x-2",
          )}
        >
          {page.privacy.lead}
          <TextLink href={page.privacy.href}>{page.privacy.label}</TextLink>
        </p>
      </Section>
    </PublicPage>
  );
}
