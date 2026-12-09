"use client";

import clsx from "clsx";
import { track } from "@/controllers/use-analytics";
import { FINAL_CALL } from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, Section } from "../parts";

// Final call to action: a tinted card with the close, Try Cloud and Self Host (one column on phones), and the MIT line.
export function FinalCallSection() {
  return (
    <Section tone="ground" labelledBy="final-call-heading">
      <Reveal className="flex flex-col items-center gap-6 rounded-[20px] bg-ln-accent-tint px-5 py-10 text-center min-[744px]:px-10 min-[744px]:py-16">
        <h2
          id="final-call-heading"
          className={clsx(ty("section"), "max-w-[820px]")}
        >
          {FINAL_CALL.title}
        </h2>
        <div className="flex w-full flex-col gap-4 min-[744px]:w-auto min-[744px]:flex-row">
          <LandingButton
            href="/signin"
            onClick={() => track("try_cloud_click", { section: "final-cta" })}
          >
            {FINAL_CALL.cloud}
          </LandingButton>
          <LandingButton
            variant="secondary"
            href="#self-host"
            onClick={() => track("self_host_click", { section: "final-cta" })}
          >
            {FINAL_CALL.selfHost}
          </LandingButton>
        </div>
        <p className={ty("caption")}>{FINAL_CALL.note}</p>
      </Reveal>
    </Section>
  );
}
