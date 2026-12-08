import { SUPPORT_EMAIL, SUPPORT_PHONES, telHref } from "@/lib/support";
import { SUPPORT_PAGE } from "./public-pages-content";
import { PublicPage } from "./PublicPage";
import { InfoCard, LinkList, TextLink } from "./PublicParts";
import { Section, SectionHeader } from "./parts";

// Apparule Support: email and phone first, then the help, deletion, safety
// and legal pages.
export function SupportPage() {
  const page = SUPPORT_PAGE;
  return (
    <PublicPage>
      <Section tone="ground" labelledBy="support-heading">
        <div className="flex flex-col gap-10">
          <SectionHeader
            prose
            {...page.header}
            titleId="support-heading"
            headingLevel="h1"
          />
          <div
            data-grid="support-contact"
            className="grid grid-cols-1 gap-3 min-[744px]:grid-cols-2 min-[744px]:gap-4"
          >
            <InfoCard icon="mail" {...page.email}>
              <TextLink href={`mailto:${SUPPORT_EMAIL}`}>
                {SUPPORT_EMAIL}
              </TextLink>
            </InfoCard>
            <InfoCard icon="phone" {...page.phone}>
              <ul className="m-0 flex list-none flex-col p-0">
                {SUPPORT_PHONES.map((phone) => (
                  <li key={phone}>
                    <TextLink href={telHref(phone)}>{phone}</TextLink>
                  </li>
                ))}
              </ul>
            </InfoCard>
          </div>
        </div>
      </Section>
      <Section tone="surface" labelledBy="more-heading">
        <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
          <SectionHeader
            prose
            eyebrow={page.more.eyebrow}
            title={page.more.title}
            titleId="more-heading"
          />
          <LinkList links={page.more.links} labelledBy="more-heading" />
        </div>
      </Section>
    </PublicPage>
  );
}
