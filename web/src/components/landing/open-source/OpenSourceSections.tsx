import { CommunitySection } from "./CommunitySection";
import { DevelopersSection } from "./DevelopersSection";
import { FaqSection } from "./FaqSection";
import { FinalCallSection } from "./FinalCallSection";
import { SelfHostSection } from "./SelfHostSection";

// Open-source edition only (ruling C75): the five sections after Get the App, as sections of the landing's own main.
export function OpenSourceSections() {
  return (
    <>
      <DevelopersSection />
      <SelfHostSection />
      <FaqSection />
      <CommunitySection />
      <FinalCallSection />
    </>
  );
}
