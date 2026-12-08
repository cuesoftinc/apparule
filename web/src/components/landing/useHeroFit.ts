import { useEffect } from "react";

// Marks the hero (#top) "screen" when its content fits one screen under the
// nav with its gap floor, else "grow" (the hero then takes its bottom section
// padding). Only the bottom padding depends on it, and a growing hero already
// ends below the fold, so the switch never moves anything on screen.
export function useHeroFit(enabled: boolean) {
  useEffect(() => {
    if (!enabled) return;
    const hero = document.getElementById("top");
    const content = hero?.querySelector<HTMLElement>(
      ":scope > :not(.ln-backdrop)",
    );
    if (!hero || !content) return;
    const update = () => {
      const cs = getComputedStyle(hero);
      const top = parseFloat(cs.paddingTop);
      const floor = top - parseFloat(cs.getPropertyValue("--landing-nav-h"));
      const need = top + content.getBoundingClientRect().height + floor;
      hero.dataset.fit =
        need <= parseFloat(cs.minHeight) + 0.5 ? "screen" : "grow";
    };
    update();
    const observer = new ResizeObserver(update);
    observer.observe(content);
    window.addEventListener("resize", update);
    return () => {
      observer.disconnect();
      window.removeEventListener("resize", update);
    };
  }, [enabled]);
}
