import { CommunitySection } from "./CommunitySection";
import { DevelopersSection } from "./DevelopersSection";
import { FaqSection } from "./FaqSection";
import { FinalCtaBand } from "./FinalCtaBand";
import { SelfHostSection } from "./SelfHostSection";

// Open-source edition only: the wrapper restores the app ground, text and font that `.landing` replaces.
export function OpenSourceSections() {
  return (
    <div
      data-testid="open-source-sections"
      className="bg-bg font-sans text-text"
    >
      <DevelopersSection />
      <SelfHostSection />
      <FaqSection />
      <CommunitySection />
      <FinalCtaBand />
    </div>
  );
}
