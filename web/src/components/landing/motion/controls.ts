// Anything a person can press or type into, or that is drawn as a control.
// motion.css repeats this list in its `:has()` rule for load reveals.
export const CONTROL_SELECTOR = [
  "a[href]",
  "button",
  "input",
  "select",
  "textarea",
  "summary",
  '[role="button"]',
  '[role="tab"]',
  '[role="link"]',
  '[tabindex]:not([tabindex="-1"])',
  "[data-control]",
].join(", ");

/** True when something inside `el` is a control. */
export function holdsControl(el: Element | null): boolean {
  return !!el && el.querySelector(CONTROL_SELECTOR) !== null;
}
