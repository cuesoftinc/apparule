import type { OrderChoice } from "@/models";

/** "Fabric: Satin. Colour: Blush." — what Try On picked, as the designer reads it. */
export function choiceLine(choice: OrderChoice | undefined): string {
  if (!choice) return "";
  return [
    choice.fabric ? `Fabric: ${choice.fabric.name}.` : "",
    choice.colour ? `Colour: ${choice.colour.name}.` : "",
  ]
    .filter(Boolean)
    .join(" ");
}
