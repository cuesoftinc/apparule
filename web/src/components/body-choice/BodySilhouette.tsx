// A small standing figure for a body choice: a woman (shoulders narrower than
// hips), a man (shoulders wider than hips) or the unisex body (even from
// shoulder to hip), drawn flat in the current colour.
import type { BodyChoice } from "@/models/entities/account";

/** Half widths of the shoulders, waist and hips on a 32 wide box. */
const WIDTHS: Record<BodyChoice, [number, number, number]> = {
  women: [11.5, 7.7, 13.4],
  men: [16, 12.8, 12.8],
  neutral: [13.4, 10.9, 12.8],
};

export function BodySilhouette({
  choice,
  className,
}: {
  choice: BodyChoice;
  className?: string;
}) {
  const [shoulder, waist, hip] = WIDTHS[choice];
  const cx = 16;
  const points = [
    `M${cx - shoulder} 14.1`,
    `Q${cx} 11.5 ${cx + shoulder} 14.1`,
    `L${cx + waist} 29.4`,
    `L${cx + hip} 39.7`,
    `L${cx + hip * 0.55} 62.7`,
    `L${cx + 1.3} 62.7`,
    `L${cx} 44.8`,
    `L${cx - 1.3} 62.7`,
    `L${cx - hip * 0.55} 62.7`,
    `L${cx - hip} 39.7`,
    `L${cx - waist} 29.4`,
    "Z",
  ].join(" ");
  return (
    <svg
      aria-hidden
      viewBox="0 0 32 64"
      width={32}
      height={64}
      className={className}
      fill="currentColor"
      data-testid={`silhouette-${choice}`}
    >
      <circle cx={cx} cy={6.4} r={5.4} />
      <path d={points} />
    </svg>
  );
}
