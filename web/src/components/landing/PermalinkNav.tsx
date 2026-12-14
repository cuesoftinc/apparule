// The landing nav over a public page a signed-out visitor opens from a shared
// link (/p/{id}, /u/{username}), scoped to its own tokens, with anchors that
// lead home.
import { LandingNav } from "@/components/landing/LandingNav";
import {
  landingBody,
  landingDisplay,
} from "@/components/landing/landing-fonts";

export function PermalinkNav() {
  return (
    <div
      className={`landing font-ln-body ${landingDisplay.variable} ${landingBody.variable}`}
    >
      <LandingNav homeHref="/" solid />
    </div>
  );
}
