import { SUPPORT_EMAIL } from "@/lib/support";
import { ty } from "./landing-type";
import {
  CHILD_SAFETY_PAGE,
  CHILD_SAFETY_SECTIONS,
} from "./public-pages-content";
import { PublicPage } from "./PublicPage";
import clsx from "clsx";
import {
  FactList,
  InfoCard,
  LinkList,
  Options,
  PROSE,
  unorphan,
  Steps,
  TextLink,
} from "./PublicParts";
import { Section, SectionHeader } from "./parts";

const SIDE = "grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]";
const PAIR = "grid grid-cols-1 gap-3 min-[744px]:grid-cols-2 min-[744px]:gap-4";
// The Ages and Protections columns share their rows, so both lists start on
// one line however their titles wrap; each list is as tall as its rows.
const WHO = "grid grid-cols-1 gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-4";
const WHO_COLUMN = "row-span-2 grid min-w-0 grid-rows-subgrid gap-4";

// Apparule Child Safety Standards: the standards against CSAE, who can use
// Apparule, how to report in the app, what happens to a report, the contact.
export function ChildSafetyPage() {
  const page = CHILD_SAFETY_PAGE;
  const ids = CHILD_SAFETY_SECTIONS;
  return (
    <PublicPage>
      <Section tone="ground" labelledBy="child-safety-heading">
        <div className="flex flex-col gap-10">
          <SectionHeader
            prose
            {...page.header}
            subtitle={unorphan(page.header.subtitle)}
            titleId="child-safety-heading"
            headingLevel="h1"
          />
          <nav
            aria-labelledby="contents-heading"
            className="flex flex-col gap-4"
          >
            <h2 id="contents-heading" className={ty("heading")}>
              {page.contents.title}
            </h2>
            <LinkList
              links={page.contents.links}
              labelledBy="contents-heading"
            />
          </nav>
        </div>
      </Section>
      <Section id={ids.standards} tone="surface" labelledBy="standards-heading">
        <div className={SIDE}>
          <SectionHeader
            prose
            eyebrow={page.standards.eyebrow}
            title={page.standards.title}
            subtitle={unorphan(page.standards.subtitle)}
            titleId="standards-heading"
          />
          <LinkList
            links={page.standards.facts}
            labelledBy="standards-heading"
          />
        </div>
      </Section>
      <Section id={ids.who} tone="ground" labelledBy="who-heading">
        <div className="flex flex-col gap-8 min-[744px]:gap-10">
          <SectionHeader
            prose
            eyebrow={page.who.eyebrow}
            title={page.who.title}
            subtitle={unorphan(page.who.subtitle)}
            titleId="who-heading"
          />
          <div data-grid="who-lists" className={WHO}>
            {[
              { id: "ages-heading", ...page.who.ages },
              { id: "protections-heading", ...page.who.protections },
            ].map((list) => (
              <div key={list.id} className={WHO_COLUMN}>
                <h3 id={list.id} className={ty("heading")}>
                  {list.title}
                </h3>
                <FactList
                  facts={list.facts}
                  labelledBy={list.id}
                  mark="neutral"
                  className="self-start"
                />
              </div>
            ))}
          </div>
        </div>
      </Section>
      <Section id={ids.report} tone="surface" labelledBy="report-heading">
        <div className="flex flex-col gap-8 min-[744px]:gap-10">
          <SectionHeader
            prose
            eyebrow={page.report.eyebrow}
            title={page.report.title}
            subtitle={unorphan(page.report.subtitle)}
            titleId="report-heading"
          />
          <div data-grid="report-ways" className={PAIR}>
            {page.report.ways.map((way) => (
              <InfoCard
                key={way.title}
                icon={way.icon}
                title={way.title}
                body={way.body}
                headingLevel="h3"
              >
                {way.options ? <Options options={way.options} /> : null}
                {way.then ? (
                  <p className={clsx(ty("body"), "w-full", PROSE)}>
                    {unorphan(way.then)}
                  </p>
                ) : null}
                {way.steps.length > 0 ? <Steps steps={way.steps} /> : null}
              </InfoCard>
            ))}
            <InfoCard
              icon="flag"
              title={page.report.reason.title}
              body={page.report.reason.body}
              headingLevel="h3"
            >
              <TextLink href={`mailto:${SUPPORT_EMAIL}`}>
                {SUPPORT_EMAIL}
              </TextLink>
            </InfoCard>
          </div>
        </div>
      </Section>
      <Section id={ids.reports} tone="ground" labelledBy="reports-heading">
        <div className={SIDE}>
          <SectionHeader
            prose
            eyebrow={page.reports.eyebrow}
            title={page.reports.title}
            titleId="reports-heading"
          />
          <FactList
            facts={page.reports.facts}
            labelledBy="reports-heading"
            mark="neutral"
          />
        </div>
      </Section>
      <Section id={ids.contact} tone="surface" labelledBy="contact-heading">
        <div className="flex flex-col gap-8 min-[744px]:gap-10">
          <SectionHeader
            prose
            eyebrow={page.contact.eyebrow}
            title={page.contact.title}
            titleId="contact-heading"
          />
          <div data-grid="child-safety-contact" className={PAIR}>
            <InfoCard icon="mail" {...page.contact.card} headingLevel="h3">
              <TextLink href={`mailto:${SUPPORT_EMAIL}`}>
                {SUPPORT_EMAIL}
              </TextLink>
            </InfoCard>
            <InfoCard
              icon="alert"
              {...page.contact.emergency}
              headingLevel="h3"
            />
          </div>
          <div className="flex flex-col gap-4">
            <h3 id="related-heading" className={ty("heading")}>
              {page.contact.related}
            </h3>
            <LinkList links={page.contact.links} labelledBy="related-heading" />
          </div>
        </div>
      </Section>
    </PublicPage>
  );
}
