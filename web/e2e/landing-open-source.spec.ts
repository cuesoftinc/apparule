// P11's guard (spec C85 P11, open-source chapter): at 1440, 1180, 834, 744
// and 393, Light and Dark, the Developers topics sit on column lines (cols 1
// to 4, 5 to 8 and 9 to 12; on tablets the icon in col 1 and the text in cols
// 2 to 7), the first contribute link's text and the self-host guide's text
// sit on their column edges, the code card and the architecture map are one
// height from 1180 (±1), no command wraps and the commands scroll sideways
// where they are wider than the card, every FAQ question's text sits on its
// column edge and each panel opens in 200 ms or less, the Community card
// spans the whole content width with the note under it, and the Final call is
// the tint band with its title on two lines at desktop and no box inside it.
// In the commercial edition the chapter is absent. Every rule prints what it
// read and fails when it read nothing; it also prints the chapter's height,
// which the open-source length budget adds to the commercial one.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [834, 744, 1440, 1180, 393] as const;
const CHAPTER = ["developers", "self-host", "faq", "community"] as const;

interface Result {
  counts: Record<string, number>;
  out: string[];
  chapter: number;
}

/** In the page: every P11 rule, with what each read. */
function measure(args: { cols: number; gutter: number; margin: number }) {
  const out: string[] = [];
  const counts: Record<string, number> = {
    topics: 0,
    edges: 0,
    stretch: 0,
    codeLines: 0,
    faqRows: 0,
    community: 0,
    finalCall: 0,
  };
  const vw = document.documentElement.clientWidth;
  const content = Math.min(1200, vw - 2 * args.margin);
  const x0 = (vw - content) / 2;
  const col = (content - (args.cols - 1) * args.gutter) / args.cols;
  const start = (n: number) => x0 + (n - 1) * (col + args.gutter);
  const end = (n: number) => start(n) + col;
  const near = (a: number, b: number, tol = 1) => Math.abs(a - b) <= tol;
  const textLeft = (el: Element) => {
    const range = document.createRange();
    range.selectNodeContents(el);
    return range.getBoundingClientRect().left;
  };
  const f = (v: number) => v.toFixed(1);

  // a. Developers: topics on the column lines
  const topics = [
    ...document.querySelectorAll<HTMLElement>('[data-testid="dev-topic"]'),
  ];
  topics.forEach((topic, i) => {
    counts.topics += 1;
    const r = topic.getBoundingClientRect();
    const icon = topic
      .querySelector("[data-topic-icon]")!
      .getBoundingClientRect();
    const text = topic
      .querySelector("[data-topic-text]")!
      .getBoundingClientRect();
    if (args.cols === 12) {
      const [a, b] = [
        [1, 4],
        [5, 8],
        [9, 12],
      ][i];
      if (!near(r.left, start(a)) || !near(r.right, end(b)))
        out.push(
          `topic ${i + 1} runs ${f(r.left)} to ${f(r.right)}, not cols ${a} to ${b} (${f(start(a))} to ${f(end(b))})`,
        );
    } else if (args.cols === 8) {
      if (!near(icon.left, start(1)))
        out.push(`topic ${i + 1} icon at ${f(icon.left)}, not col 1`);
      if (!near(text.left, start(2)) || !near(text.right, end(7)))
        out.push(
          `topic ${i + 1} text runs ${f(text.left)} to ${f(text.right)}, not cols 2 to 7 (${f(start(2))} to ${f(end(7))})`,
        );
    } else if (!near(r.left, start(1)) || !near(r.right, end(4)))
      out.push(
        `topic ${i + 1} runs ${f(r.left)} to ${f(r.right)}, not the content`,
      );
    if (i > 0 && args.cols !== 12) {
      const before = topics[i - 1].getBoundingClientRect();
      if (r.top < before.bottom)
        out.push(`topic ${i + 1} is not below topic ${i}`);
    }
  });

  // ghost link text on its column edge: the first contribute link, every
  // stacked one, and the self-host guide inside its card
  const devLinks = [
    ...document.querySelectorAll<HTMLElement>('[data-testid="dev-links"] > a'),
  ];
  devLinks.forEach((a, i) => {
    const stacked = vw < 1180;
    if (a.dataset.variant !== "ghost" || (i > 0 && !stacked)) return;
    counts.edges += 1;
    if (!near(textLeft(a), x0))
      out.push(
        `"${a.textContent?.trim()}" text at ${f(textLeft(a))}, not on the column edge ${f(x0)}`,
      );
  });
  if (vw < 1180) {
    const tops = devLinks.map((a) => a.getBoundingClientRect().top);
    if (devLinks.length !== 4)
      out.push(`${devLinks.length} developer links, not 4`);
    if (tops.some((t, i) => i > 0 && t <= tops[i - 1]))
      out.push("the developer links do not stack under 1180");
  } else {
    const tops = devLinks.map((a) => a.getBoundingClientRect().top);
    if (Math.max(...tops) - Math.min(...tops) > 0.5)
      out.push(
        `the developer links are not on one line at desktop (${tops.map(f).join(", ")})`,
      );
  }
  const guide = [
    ...document.querySelectorAll<HTMLElement>(
      '[data-testid="selfhost-snippet"] a[data-variant="ghost"]',
    ),
  ];
  for (const a of guide) {
    counts.edges += 1;
    const parent = a.parentElement!;
    const edge =
      parent.getBoundingClientRect().left +
      parseFloat(getComputedStyle(parent).paddingLeft);
    if (!near(textLeft(a), edge))
      out.push(
        `"${a.textContent?.trim()}" text at ${f(textLeft(a))}, not on the card's edge ${f(edge)}`,
      );
    const code = document
      .querySelector("[data-code-line]")!
      .getBoundingClientRect().left;
    if (!near(textLeft(a), code))
      out.push(
        `the guide's text at ${f(textLeft(a))} is off the commands' edge ${f(code)}`,
      );
  }

  // b. Self-Host: the code card and the map, one height from 1180; stacked
  // across the content below it
  const card = document
    .querySelector('[data-testid="selfhost-snippet"] > *')
    ?.getBoundingClientRect();
  const map = document
    .querySelector('[data-testid="selfhost-map"]')
    ?.getBoundingClientRect();
  if (card && map) {
    counts.stretch += 1;
    if (args.cols === 12) {
      if (!near(card.height, map.height) || !near(card.top, map.top))
        out.push(
          `code card ${f(card.height)} tall at ${f(card.top)}, map ${f(map.height)} at ${f(map.top)}: not one height`,
        );
      if (!near(card.left, start(1)) || !near(card.right, end(7)))
        out.push(
          `code card runs ${f(card.left)} to ${f(card.right)}, not cols 1 to 7`,
        );
      if (!near(map.left, start(8)) || !near(map.right, end(12)))
        out.push(
          `map runs ${f(map.left)} to ${f(map.right)}, not cols 8 to 12`,
        );
    } else {
      if (!near(card.left, x0) || !near(card.width, content))
        out.push(
          `code card ${f(card.width)} wide, not the content ${f(content)}`,
        );
      if (!near(map.top - card.bottom, 32))
        out.push(`map ${f(map.top - card.bottom)} below the code card, not 32`);
    }
  }
  // no command wraps; where the commands are wider than the card they scroll
  const region = document.querySelector<HTMLElement>("[data-code-lines]");
  for (const line of document.querySelectorAll<HTMLElement>(
    "[data-code-line]",
  )) {
    counts.codeLines += 1;
    const lh = parseFloat(getComputedStyle(line).lineHeight);
    const h = line.getBoundingClientRect().height;
    if (h > lh + 0.5) out.push(`a command wraps: ${f(h)} tall on a ${lh} line`);
  }
  if (region && region.scrollWidth > region.clientWidth + 1) {
    if (getComputedStyle(region).overflowX !== "auto")
      out.push("the commands overflow without scrolling");
    if (region.tabIndex !== 0)
      out.push("the scrolling commands are not in the tab order");
  }

  // c. FAQ: the title block in cols 1 to 4 and the rows in 5 to 12 from 1180;
  // each question's text on its column edge, rows at least 64 tall
  const list = document
    .querySelector('[data-testid="faq-list"]')
    ?.getBoundingClientRect();
  if (
    list &&
    args.cols === 12 &&
    (!near(list.left, start(5)) || !near(list.right, end(12)))
  )
    out.push(
      `the FAQ rows run ${f(list.left)} to ${f(list.right)}, not cols 5 to 12`,
    );
  for (const button of document.querySelectorAll<HTMLElement>(
    "#faq [aria-expanded]",
  )) {
    counts.faqRows += 1;
    const edge = list ? list.left : x0;
    if (!near(textLeft(button), edge))
      out.push(
        `"${button.textContent?.slice(0, 30)}" text at ${f(textLeft(button))}, not on its column edge ${f(edge)}`,
      );
    if (button.getBoundingClientRect().height < 63.5)
      out.push(
        `an FAQ row is ${f(button.getBoundingClientRect().height)} tall, under 64`,
      );
    const panel = document.getElementById(
      button.getAttribute("aria-controls")!,
    )!;
    const cs = getComputedStyle(panel);
    const props = cs.transitionProperty.split(",").map((p) => p.trim());
    const ms = Math.max(
      ...cs.transitionDuration.split(",").map((d) => parseFloat(d) * 1000),
    );
    if (!props.includes("grid-template-rows"))
      out.push(`an FAQ panel moves ${cs.transitionProperty}, not its row`);
    if (ms > 200) out.push(`an FAQ panel takes ${ms} ms, over 200`);
  }

  // d. Community: one card across the content, the note 16 below it, centred
  const community = document
    .querySelector('[data-testid="community-card"]')
    ?.getBoundingClientRect();
  if (community) {
    counts.community += 1;
    if (!near(community.left, x0) || !near(community.right, x0 + content))
      out.push(
        `the Community card runs ${f(community.left)} to ${f(community.right)}, not the content ${f(x0)} to ${f(x0 + content)}`,
      );
    const note = document
      .querySelector('[data-testid="community-card"] + p')
      ?.getBoundingClientRect();
    if (!note || !near(note.top - community.bottom, 16))
      out.push("the CueLABS note is not 16 under the card");
    else if (!near(note.left + note.width / 2, x0 + content / 2))
      out.push("the CueLABS note is not centred");
    const buttons = [
      ...document.querySelectorAll<HTMLElement>(
        '[data-testid="community-card"] a',
      ),
    ].map((a) => a.getBoundingClientRect());
    if (vw < 744) {
      const inner = community.width - 2 * 21;
      if (buttons.some((b) => b.width < inner - 0.5))
        out.push(
          `under 744 the card's buttons are ${buttons.map((b) => f(b.width)).join(", ")} wide, not across the card (${f(inner)})`,
        );
    } else if (!near(buttons[0].top, buttons[1].top, 0.5))
      out.push("Join and Roadmap are not side by side");
  }

  // e. Final call: the tint band, no box inside it, the title on two lines at desktop
  const final = document.querySelector<HTMLElement>(
    '[data-testid="final-call"]',
  );
  if (final) {
    counts.finalCall += 1;
    const section = final.closest("section")!;
    const tint = getComputedStyle(document.querySelector(".landing")!)
      .getPropertyValue("--ln-accent-tint")
      .trim();
    const probe = document.createElement("span");
    probe.style.color = tint;
    document.body.append(probe);
    const want = getComputedStyle(probe).color;
    probe.remove();
    if (getComputedStyle(section).backgroundColor !== want)
      out.push(
        `the Final call is on ${getComputedStyle(section).backgroundColor}, not the tint ${want}`,
      );
    const sr = section.getBoundingClientRect();
    if (!near(sr.left, 0) || !near(sr.width, vw))
      out.push("the Final call band is not full bleed");
    for (const el of final.querySelectorAll<HTMLElement>("*")) {
      if (el.closest("a")) continue;
      const cs = getComputedStyle(el);
      if (
        cs.backgroundColor !== "rgba(0, 0, 0, 0)" ||
        parseFloat(cs.borderTopWidth) > 0 ||
        parseFloat(cs.borderRadius) > 0
      )
        out.push(`a box inside the Final call: ${el.tagName}`);
    }
    const title = final.querySelector("h2")!;
    const lines = Math.round(
      title.getBoundingClientRect().height /
        parseFloat(getComputedStyle(title).lineHeight),
    );
    if (vw >= 1180 && lines !== 2)
      out.push(`the Final call title is ${lines} lines at desktop, not 2`);
  }

  // the chapter's height: Developers to the end of the Final call
  const first = document.getElementById("developers");
  const chapter =
    first && final
      ? final.closest("section")!.getBoundingClientRect().bottom -
        first.getBoundingClientRect().top
      : 0;
  return { counts, out, chapter } satisfies Result;
}

if (EDITION === "open-source") {
  for (const width of WIDTHS)
    for (const theme of THEMES)
      test(`P11 ${VIEWS[width].name} ${theme}: the open-source chapter on the spec geometry`, async ({
        browser,
      }) => {
        const { context, page } = await newView(browser, VIEWS[width], theme, {
          motionOff: true,
        });
        await noWebGL(page);
        await openLanding(page);
        const result = await page.evaluate(measure, band(width));
        const empty = Object.entries(result.counts)
          .filter(([, n]) => n === 0)
          .map(([rule]) => `p11.${rule} read 0 items`);
        console.info(
          `P11 ${VIEWS[width].name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings; chapter ${Math.round(result.chapter)} px`,
        );
        expect(result.counts.topics, "topics read").toBe(3);
        expect(result.counts.faqRows, "FAQ rows read").toBe(5);
        expect([...empty, ...result.out]).toEqual([]);
        await context.close();
      });

  test("P11: an FAQ row opens and closes within 200 ms and the chevron flips at once", async ({
    browser,
  }) => {
    const { context, page } = await newView(browser, VIEWS[1440], "light");
    await openLanding(page);
    const second = page.getByRole("button", {
      name: "What happens to my photos?",
    });
    await second.scrollIntoViewIfNeeded();
    const panel = page.locator("#faq-2-panel");
    expect(
      await panel.evaluate((el) => el.getBoundingClientRect().height),
    ).toBe(0);
    await second.click();
    await expect(second).toHaveAttribute("aria-expanded", "true");
    await expect(
      page.locator('#faq-2 [data-testid="faq-chevron"]'),
    ).toHaveAttribute("data-glyph", "chevron-up");
    await page.waitForTimeout(260);
    const open = await panel.evaluate((el) => ({
      h: el.getBoundingClientRect().height,
      inner: el.firstElementChild!.scrollHeight,
      opacity: getComputedStyle(el).opacity,
      animations: el.getAnimations().length,
    }));
    console.info(`P11 FAQ: open panel ${JSON.stringify(open)}`);
    expect(open.h).toBeGreaterThan(20);
    expect(Math.abs(open.h - open.inner)).toBeLessThanOrEqual(1);
    expect(open.opacity).toBe("1");
    expect(open.animations).toBe(0);
    // the first row closed as the second opened
    expect(
      await page
        .locator("#faq-1-panel")
        .evaluate((el) => el.getBoundingClientRect().height),
    ).toBe(0);
    await context.close();
  });
} else {
  test("P11: the commercial edition has no open-source chapter", async ({
    browser,
  }) => {
    const { context, page } = await newView(browser, VIEWS[1440], "light");
    await openLanding(page);
    const found = await page.evaluate(
      (ids) => ids.filter((id) => document.getElementById(id)),
      [...CHAPTER],
    );
    const sections = await page.locator(".landing section").count();
    console.info(
      `P11 commercial: read ${sections} sections; open-source sections found: ${found.length}`,
    );
    expect(sections).toBeGreaterThan(5);
    expect(found).toEqual([]);
    await expect(page.getByTestId("final-call")).toHaveCount(0);
    await context.close();
  });
}
