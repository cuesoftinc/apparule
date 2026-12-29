// How a person takes each measure with a tape: the line under its field in the
// typed form. A tailor typing for a client knows their own way and sees none.
import { N_ } from "@/i18n/marker";

export const MEASURE_HELP = N_(
  "Ask someone to hold the tape. Wear light, close clothes and stand relaxed.",
);

const FULLEST = N_("Around the fullest part, tape level.");
const UPPER_ARM = N_(
  "Around the upper arm, halfway between shoulder and elbow.",
);

export const MEASURE_HOWTO: Record<string, string> = {
  shoulder: N_(
    "Across the back, from the tip of one shoulder to the tip of the other.",
  ),
  bust: FULLEST,
  chest: FULLEST,
  under_bust: N_("Around the ribs, just under the bust."),
  bust_span: N_("Straight across, from one bust point to the other."),
  waist: N_("Around the narrowest part. Tie a string there and leave it on."),
  hip: N_("Around the fullest part of the hips and bottom."),
  shoulder_to_bust_point: N_(
    "From the side of the neck, down the front, to the bust point.",
  ),
  shoulder_to_under_bust: N_(
    "From the side of the neck, down the front, to just under the bust.",
  ),
  shoulder_to_waist: N_(
    "From the side of the neck, down the front, to the string at your waist.",
  ),
  // Two readings exist, to the waist and to the hips: no line until it is settled which one we ask for.
  half_length: N_("Ask your tailor how they take this one."),
  top_length: N_(
    "From the side of the neck, down the front, to the top of the inside leg.",
  ),
  waist_to_knee: N_(
    "From the string at your waist, down the side, to the middle of the knee.",
  ),
  gown_length: N_(
    "From the side of the neck, over the bust, to the floor, barefoot. Your tailor sets the hem.",
  ),
  skirt_length: N_(
    "From the string at your waist, down the side, to the floor, barefoot. Your tailor sets the hem.",
  ),
  trouser_length: N_(
    "From the string at your waist, down the side, to the floor, barefoot. Your tailor sets the hem. Wear them lower? Tell your tailor in the order note.",
  ),
  trouser_inseam: N_("From the top of the inside leg to the floor, barefoot."),
  thigh: N_("Around the top of the leg, just below the bottom."),
  knee: N_("Around the middle of the knee, leg straight."),
  shin: N_("From the middle of the knee to the ankle bone."),
  sleeve_length: N_(
    "From the tip of the shoulder, down the outside of a relaxed arm, to the wrist.",
  ),
  sleeve_width: UPPER_ARM,
  biceps: UPPER_ARM,
  neck: N_("Around the base of the neck, with one finger under the tape."),
};

/** The lengths those lines ask for to the floor: a body measure, which the tailor must not cut as the finished length. */
export const isFloorLength = (name: string): boolean =>
  ["trouser_length", "skirt_length", "gown_length"].includes(name);
