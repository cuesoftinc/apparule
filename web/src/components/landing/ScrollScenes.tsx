import clsx from "clsx";
import { LandingImage } from "./LandingImage";
import {
  PHONE_FALLBACK,
  REDUCED_STILLS,
  SCENE_RULES,
  SCENES,
  SECTION_COPY,
  type Scene,
} from "./landing-content";
import { TYPE } from "./landing-type";
import { IconWrap, Pill, Section, SectionHeader } from "./parts";

const KEYFRAME_SIZES =
  "(min-width: 1024px) 288px, (min-width: 744px) 162px, 172px";

function Storyboard({ scene }: { scene: Scene }) {
  return (
    <section
      aria-label={`${scene.badge}: ${scene.title}`}
      className="flex flex-col gap-4"
    >
      <div className="flex items-center gap-3">
        <Pill>{scene.badge}</Pill>
        <h3 className={TYPE.heading}>{scene.title}</h3>
      </div>
      <p className={TYPE.body}>{scene.description}</p>
      <ol
        data-grid="keyframes"
        className="m-0 grid list-none grid-cols-2 gap-4 p-0 min-[744px]:grid-cols-4"
      >
        {scene.keyframes.map((frame) => (
          <li key={frame.scroll} className="flex flex-col items-start gap-2">
            <div className="aspect-[172/200] w-full overflow-hidden rounded-2xl min-[744px]:aspect-[24/25]">
              <LandingImage
                picture={frame.picture}
                sizes={KEYFRAME_SIZES}
                className="size-full object-cover"
                position={frame.position ?? "50% 50%"}
              />
            </div>
            <Pill>{frame.scroll}</Pill>
            <p
              className={clsx(
                TYPE.body,
                "w-full max-[743px]:text-[12px] max-[743px]:leading-4",
              )}
            >
              {frame.caption}
            </p>
          </li>
        ))}
      </ol>
    </section>
  );
}

function RuleList({
  rules,
}: {
  rules: readonly {
    icon: "check" | "bookmark" | "shirt";
    title: string;
    body: string;
  }[];
}) {
  return (
    <ul
      data-grid="rules"
      className="m-0 grid list-none grid-cols-1 gap-4 p-0 min-[744px]:grid-cols-3 min-[744px]:gap-6"
    >
      {rules.map((rule) => (
        <li key={rule.title} className="flex min-w-0 items-start gap-3">
          <IconWrap name={rule.icon} size={36} />
          <div className="flex min-w-0 flex-1 flex-col gap-0.5">
            <p className={TYPE.bodyStrong}>{rule.title}</p>
            <p className={TYPE.caption}>{rule.body}</p>
          </div>
        </li>
      ))}
    </ul>
  );
}

// Scroll Scenes: three storyboards of four keyframes each, and the scene
// rules. A person who asks for less motion gets the Reduced Motion section
// instead (one still frame per scene and the phone fallback); a media query
// picks one, so the first paint is already right.
export function ScrollScenes() {
  const copy = SECTION_COPY.scenes;
  const reduced = SECTION_COPY.reduced;
  return (
    <>
      <Section
        id="scenes"
        tone="surface"
        labelledBy="scenes-heading"
        className="motion-reduce:hidden"
      >
        <div className="flex flex-col gap-10">
          <SectionHeader {...copy} titleId="scenes-heading" />
          {SCENES.map((scene) => (
            <Storyboard key={scene.badge} scene={scene} />
          ))}
          <div className="flex flex-col gap-4 rounded-[20px] border border-ln-line bg-ln-raised p-6">
            <h3 className={TYPE.heading}>{SCENE_RULES.title}</h3>
            <RuleList rules={SCENE_RULES.rules} />
          </div>
        </div>
      </Section>
      <Section
        id="scenes-still"
        tone="ground"
        labelledBy="scenes-still-heading"
        className="hidden motion-reduce:block"
      >
        <div className="flex flex-col gap-10">
          <SectionHeader {...reduced} titleId="scenes-still-heading" />
          <ul
            data-grid="stills"
            className="m-0 grid list-none grid-cols-1 gap-4 p-0 min-[744px]:grid-cols-3"
          >
            {REDUCED_STILLS.map((still) => (
              <li
                key={still.heading}
                className="flex min-w-0 flex-col items-start gap-3"
              >
                <h3 className={clsx(TYPE.heading, "w-full")}>
                  {still.heading}
                </h3>
                <div className="aspect-[13/10] w-full overflow-hidden rounded-2xl min-[744px]:aspect-auto min-[744px]:h-[300px]">
                  <LandingImage
                    picture={still.picture}
                    sizes="(min-width: 1024px) 389px, (min-width: 744px) 213px, 361px"
                    className="size-full object-cover"
                    position="50% 20%"
                  />
                </div>
                <Pill className="p-0">Still Frame</Pill>
                <p className={clsx(TYPE.body, "w-full")}>{still.caption}</p>
              </li>
            ))}
          </ul>
          <div className="flex flex-col gap-6 rounded-[20px] border border-ln-line bg-ln-surface p-6">
            <h3 className={TYPE.heading}>{PHONE_FALLBACK.title}</h3>
            <div className="grid grid-cols-1 gap-10 lg:grid-cols-2">
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {PHONE_FALLBACK.rules.map((rule) => (
                  <li key={rule.title} className="flex items-start gap-3">
                    <IconWrap name={rule.icon} size={36} />
                    <div className="flex min-w-0 flex-1 flex-col gap-0.5">
                      <p className={TYPE.bodyStrong}>{rule.title}</p>
                      <p className={TYPE.caption}>{rule.body}</p>
                    </div>
                  </li>
                ))}
              </ul>
              <ul
                data-grid="phone-stills"
                className="m-0 grid list-none grid-cols-3 gap-4 p-0"
              >
                {PHONE_FALLBACK.stills.map((still) => (
                  <li
                    key={still.badge}
                    className="flex min-w-0 flex-col items-start gap-2"
                  >
                    <div className="aspect-[172/200] w-full overflow-hidden rounded-2xl">
                      <LandingImage
                        picture={still.picture}
                        sizes="172px"
                        className="size-full object-cover"
                        position="50% 20%"
                      />
                    </div>
                    <Pill>{still.badge}</Pill>
                    <p className={TYPE.caption}>{PHONE_FALLBACK.caption}</p>
                  </li>
                ))}
              </ul>
            </div>
          </div>
        </div>
      </Section>
    </>
  );
}
