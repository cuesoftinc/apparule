import { DeviceRow } from "./device/DeviceRow";
import { Device } from "./device/Recording";
import { GET_PHONES } from "./landing-clips";
import { SECTION_COPY } from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { StoreBadges } from "./StoreBadge";
import { Section, SectionHeader } from "./parts";

// Get the App: the full-bleed tint band, the iPhone (Reels) and the Android
// (feed) side by side at the pair size, the centred header and the badges.
export function GetTheApp() {
  return (
    <Section id="get-the-app" tint labelledBy="get-heading">
      <div className="flex flex-col items-center gap-10">
        <DeviceRow labelledBy="get-heading" className="self-stretch">
          {GET_PHONES.map((clip, index) => (
            <Reveal key={clip.alt} media step={index}>
              <Device
                clip={clip}
                size="pair"
                group="get-the-app"
                order={index}
              />
            </Reveal>
          ))}
        </DeviceRow>
        <SectionHeader
          {...SECTION_COPY.getTheApp}
          titleId="get-heading"
          pattern="centred"
        />
        <Reveal>
          <StoreBadges className="justify-center" />
        </Reveal>
      </div>
    </Section>
  );
}
