import { LandingImage } from "./LandingImage";
import { StoreBadges } from "./StoreBadge";
import { GET_FACES, SECTION_COPY } from "./landing-content";
import { Section, SectionHeader } from "./parts";

// Get the App: three equal runway faces, the centred header and the badges.
export function GetTheApp() {
  return (
    <Section id="get-the-app" tone="tint" labelledBy="get-heading">
      <div className="flex flex-col items-center gap-10">
        <ul
          data-grid="faces"
          className="m-0 grid w-full max-w-[560px] list-none grid-cols-3 gap-4 p-0"
        >
          {GET_FACES.map((picture) => (
            <li
              key={picture}
              className="aspect-[176/220] overflow-hidden rounded-2xl"
            >
              <LandingImage
                picture={picture}
                sizes="176px"
                className="size-full object-cover"
                position="50% 20%"
              />
            </li>
          ))}
        </ul>
        <SectionHeader
          {...SECTION_COPY.getTheApp}
          titleId="get-heading"
          center
        />
        <StoreBadges className="justify-center" />
      </div>
    </Section>
  );
}
